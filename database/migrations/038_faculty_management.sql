BEGIN;

-- =========================================================
-- Migration 038: Faculty Management
-- Project: ClassConnect
-- Depends on:
--   002_academic_structure.sql
--   024_signed_identity_context.sql
--   028_university_application_review.sql
--   037_enforce_active_university_and_department_authorization.sql
--
-- Provides controlled faculty management operations for
-- authorized University Administrators.
-- =========================================================


-- ---------------------------------------------------------
-- 1. REQUIRED SCHEMA AND TABLE PERMISSIONS
-- ---------------------------------------------------------

GRANT EXECUTE ON FUNCTION app_private.current_user_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.current_university_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.has_university_role(TEXT, UUID, UUID)
TO classroom_security_owner;


-- Faculty access: only the columns needed by the functions.

GRANT SELECT (
    id,
    university_id,
    name,
    code,
    description,
    is_active,
    created_at,
    updated_at
)
ON public.faculties
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    name,
    code,
    description
)
ON public.faculties
TO classroom_security_owner;

GRANT UPDATE (
    name,
    code,
    description,
    is_active,
    updated_at
)
ON public.faculties
TO classroom_security_owner;


-- Department access: used to check active departments.

GRANT SELECT (
    id,
    university_id,
    faculty_id,
    is_active
)
ON public.departments
TO classroom_security_owner;


-- Audit access: no direct audit-table access is granted
-- to classroom_app.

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


GRANT USAGE, CREATE ON SCHEMA app_private TO classroom_security_owner;

SET ROLE classroom_security_owner;

-- ---------------------------------------------------------
-- 2. CREATE FACULTY
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.create_faculty(
    p_university_id UUID,
    p_name TEXT,
    p_code TEXT DEFAULT NULL,
    p_description TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_faculty_id UUID;
    v_name TEXT;
    v_code TEXT;
    v_description TEXT;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF p_university_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    v_name := NULLIF(BTRIM(p_name), '');
    v_code := NULLIF(BTRIM(p_code), '');
    v_description := NULLIF(BTRIM(p_description), '');

    IF v_name IS NULL OR LENGTH(v_name) > 200 THEN
        RAISE EXCEPTION 'Faculty name is required and must not exceed 200 characters.'
            USING ERRCODE = '22023';
    END IF;

    IF v_code IS NOT NULL AND LENGTH(v_code) > 50 THEN
        RAISE EXCEPTION 'Faculty code must not exceed 50 characters.'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.faculties (
        university_id,
        name,
        code,
        description
    )
    VALUES (
        p_university_id,
        v_name,
        v_code,
        v_description
    )
    RETURNING id INTO v_faculty_id;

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
        'faculty_created',
        'faculty',
        v_faculty_id,
        jsonb_build_object(
            'name', v_name,
            'code', v_code
        )
    );

    RETURN v_faculty_id;
END;
$function$;


-- ---------------------------------------------------------
-- 3. LIST FACULTIES
-- Includes active and inactive faculties.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.list_faculties(
    p_university_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    name VARCHAR(200),
    code VARCHAR(50),
    description TEXT,
    is_active BOOLEAN,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
    IF p_university_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        f.id,
        f.university_id,
        f.name,
        f.code,
        f.description,
        f.is_active,
        f.created_at,
        f.updated_at
    FROM public.faculties AS f
    WHERE f.university_id = p_university_id
    ORDER BY LOWER(f.name), f.id;
END;
$function$;


-- ---------------------------------------------------------
-- 4. GET ONE FACULTY
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.get_faculty(
    p_university_id UUID,
    p_faculty_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    name VARCHAR(200),
    code VARCHAR(50),
    description TEXT,
    is_active BOOLEAN,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
    IF p_university_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        f.id,
        f.university_id,
        f.name,
        f.code,
        f.description,
        f.is_active,
        f.created_at,
        f.updated_at
    FROM public.faculties AS f
    WHERE f.id = p_faculty_id
      AND f.university_id = p_university_id;
END;
$function$;


-- ---------------------------------------------------------
-- 5. UPDATE FACULTY
-- p_changes supports partial updates.
-- Allowed keys: name, code, description.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.update_faculty(
    p_university_id UUID,
    p_faculty_id UUID,
    p_changes JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_faculty public.faculties%ROWTYPE;
    v_name TEXT;
    v_code TEXT;
    v_description TEXT;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF p_university_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_changes IS NULL
       OR jsonb_typeof(p_changes) <> 'object'
       OR p_changes = '{}'::jsonb
    THEN
        RAISE EXCEPTION 'A non-empty update object is required.'
            USING ERRCODE = '22023';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM jsonb_object_keys(p_changes) AS item(key)
        WHERE item.key NOT IN ('name', 'code', 'description')
    ) THEN
        RAISE EXCEPTION 'The update contains unsupported fields.'
            USING ERRCODE = '22023';
    END IF;

    IF p_changes ? 'name' AND (
        jsonb_typeof(p_changes->'name') <> 'string'
        OR NULLIF(BTRIM(p_changes->>'name'), '') IS NULL
        OR LENGTH(BTRIM(p_changes->>'name')) > 200
    ) THEN
        RAISE EXCEPTION 'Faculty name must be a non-empty string of at most 200 characters.'
            USING ERRCODE = '22023';
    END IF;

    IF p_changes ? 'code'
       AND jsonb_typeof(p_changes->'code') NOT IN ('string', 'null')
    THEN
        RAISE EXCEPTION 'Faculty code must be a string or null.'
            USING ERRCODE = '22023';
    END IF;

    IF p_changes ? 'description'
       AND jsonb_typeof(p_changes->'description') NOT IN ('string', 'null')
    THEN
        RAISE EXCEPTION 'Faculty description must be a string or null.'
            USING ERRCODE = '22023';
    END IF;

    IF p_changes ? 'code'
       AND LENGTH(BTRIM(COALESCE(p_changes->>'code', ''))) > 50
    THEN
        RAISE EXCEPTION 'Faculty code must not exceed 50 characters.'
            USING ERRCODE = '22023';
    END IF;

    SELECT *
    INTO v_faculty
    FROM public.faculties AS f
    WHERE f.id = p_faculty_id
      AND f.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Faculty not found.'
            USING ERRCODE = 'P0002';
    END IF;

    v_name := CASE
        WHEN p_changes ? 'name'
            THEN BTRIM(p_changes->>'name')
        ELSE v_faculty.name
    END;

    v_code := CASE
        WHEN p_changes ? 'code'
            THEN NULLIF(BTRIM(p_changes->>'code'), '')
        ELSE v_faculty.code
    END;

    v_description := CASE
        WHEN p_changes ? 'description'
            THEN NULLIF(BTRIM(p_changes->>'description'), '')
        ELSE v_faculty.description
    END;

    UPDATE public.faculties
    SET
        name = v_name,
        code = v_code,
        description = v_description,
        updated_at = clock_timestamp()
    WHERE id = p_faculty_id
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
        'academic_configuration',
        'faculty_updated',
        'faculty',
        p_faculty_id,
        jsonb_build_object(
            'changed_fields',
            (
                SELECT jsonb_agg(item.key ORDER BY item.key)
                FROM jsonb_object_keys(p_changes) AS item(key)
            )
        )
    );

    RETURN p_faculty_id;
END;
$function$;


-- ---------------------------------------------------------
-- 6. DEACTIVATE FACULTY
-- Active departments prevent deactivation.
-- Inactive departments do not.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.deactivate_faculty(
    p_university_id UUID,
    p_faculty_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_faculty public.faculties%ROWTYPE;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF p_university_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    SELECT *
    INTO v_faculty
    FROM public.faculties AS f
    WHERE f.id = p_faculty_id
      AND f.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Faculty not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT v_faculty.is_active THEN
        RAISE EXCEPTION 'Faculty is already inactive.'
            USING ERRCODE = '23514';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.departments AS d
        WHERE d.faculty_id = p_faculty_id
          AND d.university_id = p_university_id
          AND d.is_active = TRUE
    ) THEN
        RAISE EXCEPTION 'Faculty cannot be deactivated while it has active departments.'
            USING ERRCODE = '23514';
    END IF;

    UPDATE public.faculties
    SET
        is_active = FALSE,
        updated_at = clock_timestamp()
    WHERE id = p_faculty_id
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
        'academic_configuration',
        'faculty_deactivated',
        'faculty',
        p_faculty_id,
        jsonb_build_object(
            'previous_status', 'active',
            'new_status', 'inactive'
        )
    );

    RETURN p_faculty_id;
END;
$function$;


-- ---------------------------------------------------------
-- 7. REACTIVATE FACULTY
-- Does not automatically reactivate departments.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.reactivate_faculty(
    p_university_id UUID,
    p_faculty_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_faculty public.faculties%ROWTYPE;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF p_university_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    SELECT *
    INTO v_faculty
    FROM public.faculties AS f
    WHERE f.id = p_faculty_id
      AND f.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Faculty not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_faculty.is_active THEN
        RAISE EXCEPTION 'Faculty is already active.'
            USING ERRCODE = '23514';
    END IF;

    UPDATE public.faculties
    SET
        is_active = TRUE,
        updated_at = clock_timestamp()
    WHERE id = p_faculty_id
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
        'academic_configuration',
        'faculty_reactivated',
        'faculty',
        p_faculty_id,
        jsonb_build_object(
            'previous_status', 'inactive',
            'new_status', 'active'
        )
    );

    RETURN p_faculty_id;
END;
$function$;

-- ---------------------------------------------------------
-- 9. FUNCTION EXECUTION PERMISSIONS
-- ---------------------------------------------------------

REVOKE ALL ON FUNCTION
    app_private.create_faculty(UUID, TEXT, TEXT, TEXT)
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.list_faculties(UUID)
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.get_faculty(UUID, UUID)
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.update_faculty(UUID, UUID, JSONB)
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.deactivate_faculty(UUID, UUID)
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.reactivate_faculty(UUID, UUID)
FROM PUBLIC;


GRANT EXECUTE ON FUNCTION
    app_private.create_faculty(UUID, TEXT, TEXT, TEXT)
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.list_faculties(UUID)
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.get_faculty(UUID, UUID)
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.update_faculty(UUID, UUID, JSONB)
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.deactivate_faculty(UUID, UUID)
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.reactivate_faculty(UUID, UUID)
TO classroom_app;

RESET ROLE;

COMMIT;