
BEGIN;

-- =========================================================
-- Migration 043: Academic Programme Management
-- Depends on:
--   002_academic_structure.sql
--   039_department_admin_appointments_and_assignments.sql
--   041_department_management.sql
--   042_programme_enrollment_management.sql
--
-- Provides controlled programme management operations
-- for appointed and assigned Department Administrators.
-- =========================================================


-- ---------------------------------------------------------
-- 1. REQUIRED FUNCTION PERMISSIONS
-- ---------------------------------------------------------

GRANT EXECUTE ON FUNCTION app_private.current_user_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.current_university_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.has_university_role(TEXT, UUID, UUID)
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 2. DEPARTMENT READ ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    is_active
)
ON public.departments
TO classroom_security_owner;

GRANT UPDATE (is_active)
ON public.departments
TO classroom_security_owner;

-- ---------------------------------------------------------
-- 3. ACADEMIC PROGRAMME ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    department_id,
    name,
    code,
    award_type,
    duration_years,
    description,
    status,
    created_at,
    updated_at
)
ON public.academic_programmes
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    department_id,
    name,
    code,
    award_type,
    duration_years,
    description
)
ON public.academic_programmes
TO classroom_security_owner;

GRANT UPDATE (
    name,
    code,
    award_type,
    duration_years,
    description,
    status,
    updated_at
)
ON public.academic_programmes
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 4. PROGRAMME ENROLMENT READ ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    programme_id,
    status
)
ON public.programme_enrollments
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 5. AUDIT LOG ACCESS
-- ---------------------------------------------------------

GRANT INSERT (
    university_id,
    actor_user_id,
    event_category,
    event_type,
    resource_type,
    resource_id,
    metadata
)
ON public.audit_logs
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 6. FUNCTION CREATION PERMISSION
-- ---------------------------------------------------------

GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;


-- ---------------------------------------------------------
-- 7. CREATE ACADEMIC PROGRAMME
-- Only an assigned Department Admin can create a programme.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.create_academic_programme(
    p_university_id UUID,
    p_department_id UUID,
    p_name TEXT,
    p_code TEXT,
    p_award_type TEXT DEFAULT NULL,
    p_duration_years NUMERIC DEFAULT NULL,
    p_description TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_is_active BOOLEAN;
    v_programme_id UUID;
    v_name TEXT;
    v_code TEXT;
    v_award_type TEXT;
    v_description TEXT;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_university_id IS NULL
       OR p_department_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Validate programme details.
    v_name := NULLIF(BTRIM(p_name), '');
    v_code := NULLIF(BTRIM(p_code), '');
    v_award_type := NULLIF(BTRIM(p_award_type), '');
    v_description := NULLIF(BTRIM(p_description), '');

    IF v_name IS NULL
       OR LENGTH(v_name) < 2
       OR LENGTH(v_name) > 255
    THEN
        RAISE EXCEPTION
            'Programme name must contain between 2 and 255 characters.'
            USING ERRCODE = '22023';
    END IF;

    IF v_code IS NULL OR LENGTH(v_code) > 50 THEN
        RAISE EXCEPTION
            'Programme code is required and cannot exceed 50 characters.'
            USING ERRCODE = '22023';
    END IF;

    IF v_award_type IS NOT NULL
       AND LENGTH(v_award_type) > 100
    THEN
        RAISE EXCEPTION
            'Award type cannot exceed 100 characters.'
            USING ERRCODE = '22023';
    END IF;

    IF p_duration_years IS NOT NULL
       AND p_duration_years <= 0
    THEN
        RAISE EXCEPTION
            'Programme duration must be greater than zero.'
            USING ERRCODE = '22023';
    END IF;

    -- Lock and verify the department.
    SELECT department.is_active
    INTO v_department_is_active
    FROM public.departments AS department
    WHERE department.id = p_department_id
      AND department.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT v_department_is_active THEN
        RAISE EXCEPTION
            'Cannot create a programme under an inactive department.'
            USING ERRCODE = '23514';
    END IF;

    -- Verify the actor's department assignment.
    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            p_department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION
            'You are not assigned to manage this department.'
            USING ERRCODE = '42501';
    END IF;

    -- Create the academic programme.
    INSERT INTO public.academic_programmes (
        university_id,
        department_id,
        name,
        code,
        award_type,
        duration_years,
        description
    )
    VALUES (
        p_university_id,
        p_department_id,
        v_name,
        v_code,
        v_award_type,
        p_duration_years,
        v_description
    )
    RETURNING id INTO v_programme_id;

    -- Record programme creation.
    INSERT INTO public.audit_logs (
        university_id,
        actor_user_id,
        event_category,
        event_type,
        resource_type,
        resource_id,
        metadata
    )
    VALUES (
        p_university_id,
        v_actor_id,
        'academic_configuration',
        'academic_programme_created',
        'academic_programme',
        v_programme_id,
        jsonb_build_object(
            'department_id', p_department_id,
            'name', v_name,
            'code', v_code,
            'award_type', v_award_type,
            'duration_years', p_duration_years
        )
    );

    RETURN v_programme_id;
END;
$function$;


-- ---------------------------------------------------------
-- 8. LIST ACADEMIC PROGRAMMES
-- Returns programmes in departments assigned to the actor.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.list_academic_programmes(
    p_university_id UUID,
    p_department_id UUID DEFAULT NULL,
    p_status TEXT DEFAULT NULL
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    department_id UUID,
    name VARCHAR(255),
    code VARCHAR(50),
    award_type VARCHAR(100),
    duration_years NUMERIC(3,1),
    description TEXT,
    status VARCHAR(20),
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
    IF p_university_id IS NULL
       OR app_private.current_user_id() IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_status IS NOT NULL
       AND p_status NOT IN ('active', 'inactive', 'archived')
    THEN
        RAISE EXCEPTION 'Invalid programme status.'
            USING ERRCODE = '22023';
    END IF;

    IF p_department_id IS NOT NULL
       AND NOT COALESCE(
            app_private.has_university_role(
                'department_admin',
                p_university_id,
                p_department_id
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION
            'You are not assigned to manage this department.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        programme.id,
        programme.university_id,
        programme.department_id,
        programme.name,
        programme.code,
        programme.award_type,
        programme.duration_years,
        programme.description,
        programme.status,
        programme.created_at,
        programme.updated_at
    FROM public.academic_programmes AS programme
    WHERE programme.university_id = p_university_id
      AND (
          p_department_id IS NULL
          OR programme.department_id = p_department_id
      )
      AND (
          p_status IS NULL
          OR programme.status = p_status
      )
      AND app_private.has_university_role(
          'department_admin',
          p_university_id,
          programme.department_id
      )
    ORDER BY programme.created_at DESC;
END;
$function$;



-- =========================================================
-- 9. Get an Academic Programme
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.get_academic_programme(
    p_university_id UUID,
    p_programme_id UUID
)
RETURNS SETOF public.academic_programmes
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
    v_actor_id UUID;
    v_current_university_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();
    v_current_university_id := app_private.current_university_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    IF v_current_university_id IS DISTINCT FROM p_university_id THEN
        RAISE EXCEPTION 'University access denied'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT programme.*
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
      AND app_private.has_university_role(
          'department_admin',
          p_university_id,
          programme.department_id
      );
END;
$$;


-- =========================================================
-- 10. Update an Academic Programme
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.update_academic_programme(
    p_university_id UUID,
    p_programme_id UUID,
    p_name TEXT DEFAULT NULL,
    p_code TEXT DEFAULT NULL,
    p_award_type TEXT DEFAULT NULL,
    p_duration_years NUMERIC DEFAULT NULL,
    p_description TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
    v_actor_id UUID;
    v_current_university_id UUID;
    v_programme public.academic_programmes%ROWTYPE;
BEGIN
    v_actor_id := app_private.current_user_id();
    v_current_university_id := app_private.current_university_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    IF v_current_university_id IS DISTINCT FROM p_university_id THEN
        RAISE EXCEPTION 'University access denied'
            USING ERRCODE = '42501';
    END IF;

    IF p_name IS NULL
       AND p_code IS NULL
       AND p_award_type IS NULL
       AND p_duration_years IS NULL
       AND p_description IS NULL THEN
        RAISE EXCEPTION 'At least one field must be provided';
    END IF;

    IF p_name IS NOT NULL
       AND (char_length(btrim(p_name)) < 2
            OR char_length(btrim(p_name)) > 255) THEN
        RAISE EXCEPTION 'Programme name must be between 2 and 255 characters';
    END IF;

    IF p_code IS NOT NULL
       AND (char_length(btrim(p_code)) < 1
            OR char_length(btrim(p_code)) > 50) THEN
        RAISE EXCEPTION 'Programme code must be between 1 and 50 characters';
    END IF;

    IF p_award_type IS NOT NULL
       AND char_length(btrim(p_award_type)) > 100 THEN
        RAISE EXCEPTION 'Award type cannot exceed 100 characters';
    END IF;

    IF p_duration_years IS NOT NULL
       AND p_duration_years <= 0 THEN
        RAISE EXCEPTION 'Programme duration must be greater than zero';
    END IF;

    SELECT programme.*
    INTO v_programme
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF NOT COALESCE(
    app_private.has_university_role(
        'department_admin',
        p_university_id,
        v_programme.department_id
    ),
    FALSE
) THEN
        RAISE EXCEPTION 'Department access denied'
            USING ERRCODE = '42501';
    END IF;


    UPDATE public.academic_programmes
    SET
        name = CASE WHEN p_name IS NOT NULL
                    THEN btrim(p_name) ELSE name END,
        code = CASE WHEN p_code IS NOT NULL
                    THEN btrim(p_code) ELSE code END,
        award_type = CASE WHEN p_award_type IS NOT NULL
                          THEN NULLIF(btrim(p_award_type), '')
                          ELSE award_type END,
        duration_years = CASE WHEN p_duration_years IS NOT NULL
                              THEN p_duration_years ELSE duration_years END,
        description = CASE WHEN p_description IS NOT NULL
                           THEN NULLIF(btrim(p_description), '')
                           ELSE description END,
        updated_at = pg_catalog.now()
    WHERE id = p_programme_id
      AND university_id = p_university_id;

    INSERT INTO public.audit_logs (
        university_id,
        actor_user_id,
        event_category,
        event_type,
        resource_type,
        resource_id,
        metadata
    )
    VALUES (
        p_university_id,
        v_actor_id,
        'academic_management',
        'academic_programme_updated',
        'academic_programme',
        p_programme_id,
        pg_catalog.jsonb_build_object(
            'previous_values',
            pg_catalog.jsonb_build_object(
                'name', v_programme.name,
                'code', v_programme.code,
                'award_type', v_programme.award_type,
                'duration_years', v_programme.duration_years,
                'description', v_programme.description
            ),
            'new_values',
            pg_catalog.jsonb_build_object(
                'name', COALESCE(btrim(p_name), v_programme.name),
                'code', COALESCE(btrim(p_code), v_programme.code),
                'award_type', CASE
                    WHEN p_award_type IS NOT NULL
                    THEN NULLIF(btrim(p_award_type), '')
                    ELSE v_programme.award_type
                END,
                'duration_years', COALESCE(
                    p_duration_years,
                    v_programme.duration_years
                ),
                'description', CASE
                    WHEN p_description IS NOT NULL
                    THEN NULLIF(btrim(p_description), '')
                    ELSE v_programme.description
                END
            )
        )
    );

    RETURN p_programme_id;

END;
$$;


-- =========================================================
-- 11. Deactivate an Academic Programme
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.deactivate_academic_programme(
    p_university_id UUID,
    p_programme_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
    v_actor_id UUID;
    v_current_university_id UUID;
    v_programme public.academic_programmes%ROWTYPE;
BEGIN
    v_actor_id := app_private.current_user_id();
    v_current_university_id := app_private.current_university_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    IF v_current_university_id IS DISTINCT FROM p_university_id THEN
        RAISE EXCEPTION 'University access denied'
            USING ERRCODE = '42501';
    END IF;

    SELECT programme.*
    INTO v_programme
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            v_programme.department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION 'Department access denied'
            USING ERRCODE = '42501';
    END IF;

    IF v_programme.status = 'archived' THEN
        RAISE EXCEPTION 'Archived programmes cannot be deactivated';
    END IF;

    IF v_programme.status = 'inactive' THEN
        RETURN p_programme_id;
    END IF;

    UPDATE public.academic_programmes
    SET
        status = 'inactive',
        updated_at = pg_catalog.now()
    WHERE id = p_programme_id
      AND university_id = p_university_id;

    INSERT INTO public.audit_logs (
        university_id,
        actor_user_id,
        event_category,
        event_type,
        resource_type,
        resource_id,
        metadata
    )
    VALUES (
        p_university_id,
        v_actor_id,
        'academic_management',
        'academic_programme_deactivated',
        'academic_programme',
        p_programme_id,
        pg_catalog.jsonb_build_object(
            'previous_status', v_programme.status,
            'new_status', 'inactive'
        )
    );

    RETURN p_programme_id;
END;
$$;


-- =========================================================
-- 12. Reactivate an Academic Programme
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.reactivate_academic_programme(
    p_university_id UUID,
    p_programme_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
    v_actor_id UUID;
    v_current_university_id UUID;
    v_programme public.academic_programmes%ROWTYPE;
    v_department_is_active BOOLEAN;
BEGIN
    v_actor_id := app_private.current_user_id();
    v_current_university_id := app_private.current_university_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    IF v_current_university_id IS DISTINCT FROM p_university_id THEN
        RAISE EXCEPTION 'University access denied'
            USING ERRCODE = '42501';
    END IF;

    SELECT programme.*
    INTO v_programme
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF NOT COALESCE(
    app_private.has_university_role(
        'department_admin',
        p_university_id,
        v_programme.department_id
    ),
    FALSE
) THEN
        RAISE EXCEPTION 'Department access denied'
            USING ERRCODE = '42501';
    END IF;

    IF v_programme.status = 'archived' THEN
        RAISE EXCEPTION 'Archived programmes cannot be reactivated';
    END IF;

    IF v_programme.status = 'active' THEN
        RETURN p_programme_id;
    END IF;

    SELECT department.is_active
    INTO v_department_is_active
    FROM public.departments AS department
    WHERE department.id = v_programme.department_id
      AND department.university_id = p_university_id;

    IF v_department_is_active IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION 'Programme department must be active before reactivation';
    END IF;

    UPDATE public.academic_programmes
    SET
        status = 'active',
        updated_at = pg_catalog.now()
    WHERE id = p_programme_id
      AND university_id = p_university_id;

    INSERT INTO public.audit_logs (
        university_id,
        actor_user_id,
        event_category,
        event_type,
        resource_type,
        resource_id,
        metadata
    )
    VALUES (
        p_university_id,
        v_actor_id,
        'academic_management',
        'academic_programme_reactivated',
        'academic_programme',
        p_programme_id,
        pg_catalog.jsonb_build_object(
            'previous_status', v_programme.status,
            'new_status', 'active'
        )
    );

    RETURN p_programme_id;
END;
$$;



-- =========================================================
-- 13. Archive an Academic Programme
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.archive_academic_programme(
    p_university_id UUID,
    p_programme_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
    v_actor_id UUID;
    v_current_university_id UUID;
    v_programme public.academic_programmes%ROWTYPE;
BEGIN
    v_actor_id := app_private.current_user_id();
    v_current_university_id := app_private.current_university_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '42501';
    END IF;

    IF v_current_university_id IS DISTINCT FROM p_university_id THEN
        RAISE EXCEPTION 'University access denied'
            USING ERRCODE = '42501';
    END IF;

    SELECT programme.*
    INTO v_programme
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            v_programme.department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION 'Department access denied'
            USING ERRCODE = '42501';
    END IF;

    IF v_programme.status = 'archived' THEN
        RETURN p_programme_id;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.programme_enrollments AS enrollment
        WHERE enrollment.university_id = p_university_id
          AND enrollment.programme_id = p_programme_id
          AND enrollment.status IN ('active', 'suspended')
    ) THEN
        RAISE EXCEPTION
            'Programme cannot be archived while active or suspended student enrolments exist';
    END IF;

    UPDATE public.academic_programmes
    SET
        status = 'archived',
        updated_at = pg_catalog.now()
    WHERE id = p_programme_id
      AND university_id = p_university_id;

    INSERT INTO public.audit_logs (
        university_id,
        actor_user_id,
        event_category,
        event_type,
        resource_type,
        resource_id,
        metadata
    )
    VALUES (
        p_university_id,
        v_actor_id,
        'academic_management',
        'academic_programme_archived',
        'academic_programme',
        p_programme_id,
        pg_catalog.jsonb_build_object(
            'previous_status', v_programme.status,
            'new_status', 'archived'
        )
    );

    RETURN p_programme_id;
END;
$$;


-- =========================================================
-- 14. FUNCTION PERMISSIONS AND MIGRATION COMPLETION
-- =========================================================

RESET ROLE;

-- Remove temporary function-creation permission.
REVOKE CREATE ON SCHEMA app_private
FROM classroom_security_owner;

-- Revoke default PUBLIC execution access.

REVOKE ALL ON FUNCTION
    app_private.create_academic_programme(
        UUID, UUID, TEXT, TEXT, TEXT, NUMERIC, TEXT
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.list_academic_programmes(
        UUID, UUID, TEXT
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.get_academic_programme(
        UUID, UUID
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.update_academic_programme(
        UUID, UUID, TEXT, TEXT, TEXT, NUMERIC, TEXT
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.deactivate_academic_programme(
        UUID, UUID
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.reactivate_academic_programme(
        UUID, UUID
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.archive_academic_programme(
        UUID, UUID
    )
FROM PUBLIC;


-- Grant execution access to the application role.

GRANT EXECUTE ON FUNCTION
    app_private.create_academic_programme(
        UUID, UUID, TEXT, TEXT, TEXT, NUMERIC, TEXT
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.list_academic_programmes(
        UUID, UUID, TEXT
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.get_academic_programme(
        UUID, UUID
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.update_academic_programme(
        UUID, UUID, TEXT, TEXT, TEXT, NUMERIC, TEXT
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.deactivate_academic_programme(
        UUID, UUID
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.reactivate_academic_programme(
        UUID, UUID
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.archive_academic_programme(
        UUID, UUID
    )
TO classroom_app;

COMMIT;
