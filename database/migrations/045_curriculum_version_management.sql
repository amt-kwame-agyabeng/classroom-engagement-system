BEGIN;

-- =========================================================
-- Migration 045: Curriculum Version Management
--
-- Depends on:
--   002_academic_structure.sql
--   039_department_admin_appointments_and_assignments.sql
--   041_department_management.sql
--   042_programme_enrollment_management.sql
--   043_programme_management.sql
--   044_programme_management_hardening.sql
--
-- Provides controlled curriculum version management
-- for assigned Department Administrators.
--
-- Existing enrolments and curriculum history are preserved.
-- =========================================================


-- ---------------------------------------------------------
-- 1. REQUIRED IDENTITY AND AUTHORIZATION PERMISSIONS
-- ---------------------------------------------------------

GRANT EXECUTE ON FUNCTION app_private.current_user_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.current_university_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.has_university_role(
    TEXT, UUID, UUID
)
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 2. CURRICULUM VERSION READ ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    programme_id,
    version_label,
    description,
    effective_from,
    effective_to,
    is_current,
    created_at
)
ON public.curriculum_versions
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 3. CURRICULUM VERSION INSERT ACCESS
-- ---------------------------------------------------------

GRANT INSERT (
    university_id,
    programme_id,
    version_label,
    description,
    effective_from,
    effective_to,
    is_current
)
ON public.curriculum_versions
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 4. CURRICULUM VERSION UPDATE ACCESS
-- ---------------------------------------------------------

GRANT UPDATE (
    version_label,
    description,
    effective_from,
    effective_to,
    is_current
)
ON public.curriculum_versions
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 5. ENROLMENT REFERENCES
-- Used to protect version labels after enrolment usage.
-- ---------------------------------------------------------

GRANT SELECT (
    university_id,
    programme_id,
    curriculum_version_id
)
ON public.programme_enrollments
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 6. PROGRAMME COURSE REFERENCES
-- Used to protect version labels after courses are attached.
-- ---------------------------------------------------------

GRANT SELECT (
    university_id,
    curriculum_version_id
)
ON public.programme_courses
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 7. AUDIT LOG ACCESS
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
-- 8. FUNCTION CREATION PERMISSION
-- ---------------------------------------------------------

GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;

-- =========================================================
-- 9. CREATE CURRICULUM VERSION
-- Only an assigned Department Admin can create a version
-- under an active programme in an active department.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.create_curriculum_version(
    p_university_id UUID,
    p_programme_id UUID,
    p_version_label TEXT,
    p_effective_from DATE,
    p_effective_to DATE DEFAULT NULL,
    p_description TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_department_is_active BOOLEAN;
    v_programme_status TEXT;
    v_version_label TEXT;
    v_description TEXT;
    v_curriculum_version_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_university_id IS NULL
       OR p_programme_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Validate input.
    v_version_label := NULLIF(BTRIM(p_version_label), '');
    v_description := NULLIF(BTRIM(p_description), '');

    IF v_version_label IS NULL
       OR LENGTH(v_version_label) > 50
    THEN
        RAISE EXCEPTION
            'Version label is required and cannot exceed 50 characters.'
            USING ERRCODE = '22023';
    END IF;

    IF p_effective_from IS NULL THEN
        RAISE EXCEPTION
            'An effective start date is required.'
            USING ERRCODE = '22023';
    END IF;

    IF p_effective_to IS NOT NULL
       AND p_effective_to < p_effective_from
    THEN
        RAISE EXCEPTION
            'Effective end date cannot precede the start date.'
            USING ERRCODE = '22023';
    END IF;

    -- Obtain the department ID without locking the programme.
    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Lock the department first.
    SELECT department.is_active
    INTO v_department_is_active
    FROM public.departments AS department
    WHERE department.id = v_department_id
      AND department.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme department not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_department_is_active IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION
            'Cannot create a curriculum version under an inactive department.'
            USING ERRCODE = '23514';
    END IF;

    -- Lock the programme after the department.
    SELECT programme.status
    INTO v_programme_status
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
      AND programme.department_id = v_department_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_programme_status <> 'active' THEN
        RAISE EXCEPTION
            'Cannot create a curriculum version under an inactive or archived programme.'
            USING ERRCODE = '23514';
    END IF;

    -- Verify Department Admin assignment.
    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            v_department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION
            'You are not assigned to manage this department.'
            USING ERRCODE = '42501';
    END IF;

    -- Create the curriculum version.
    INSERT INTO public.curriculum_versions (
        university_id,
        programme_id,
        version_label,
        description,
        effective_from,
        effective_to,
        is_current
    )
    VALUES (
        p_university_id,
        p_programme_id,
        v_version_label,
        v_description,
        p_effective_from,
        p_effective_to,
        FALSE
    )
    RETURNING id INTO v_curriculum_version_id;

    -- Record the action.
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
        'curriculum_version_created',
        'curriculum_version',
        v_curriculum_version_id,
        pg_catalog.jsonb_build_object(
            'programme_id', p_programme_id,
            'version_label', v_version_label,
            'effective_from', p_effective_from,
            'effective_to', p_effective_to
        )
    );

    RETURN v_curriculum_version_id;
END;
$function$;

-- =========================================================
-- 10. LIST CURRICULUM VERSIONS
-- Returns current and historical versions for an assigned
-- Department Admin.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.list_curriculum_versions(
    p_university_id UUID,
    p_programme_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    programme_id UUID,
    version_label VARCHAR(50),
    description TEXT,
    effective_from DATE,
    effective_to DATE,
    is_current BOOLEAN,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_university_id IS NULL
       OR p_programme_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            v_department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION
            'You are not assigned to manage this department.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        curriculum.id,
        curriculum.university_id,
        curriculum.programme_id,
        curriculum.version_label,
        curriculum.description,
        curriculum.effective_from,
        curriculum.effective_to,
        curriculum.is_current,
        curriculum.created_at
    FROM public.curriculum_versions AS curriculum
    WHERE curriculum.university_id = p_university_id
      AND curriculum.programme_id = p_programme_id
    ORDER BY curriculum.effective_from DESC,
             curriculum.created_at DESC;
END;
$function$;

-- =========================================================
-- 11. GET CURRICULUM VERSION
-- Returns one curriculum version for an assigned
-- Department Admin.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.get_curriculum_version(
    p_university_id UUID,
    p_programme_id UUID,
    p_curriculum_version_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    programme_id UUID,
    version_label VARCHAR(50),
    description TEXT,
    effective_from DATE,
    effective_to DATE,
    is_current BOOLEAN,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_university_id IS NULL
       OR p_programme_id IS NULL
       OR p_curriculum_version_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            v_department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION
            'You are not assigned to manage this department.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        curriculum.id,
        curriculum.university_id,
        curriculum.programme_id,
        curriculum.version_label,
        curriculum.description,
        curriculum.effective_from,
        curriculum.effective_to,
        curriculum.is_current,
        curriculum.created_at
    FROM public.curriculum_versions AS curriculum
    WHERE curriculum.id = p_curriculum_version_id
      AND curriculum.university_id = p_university_id
      AND curriculum.programme_id = p_programme_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Curriculum version not found.'
            USING ERRCODE = 'P0002';
    END IF;
END;
$function$;

-- =========================================================
-- 12. UPDATE CURRICULUM VERSION
-- Version label is immutable once referenced by an
-- enrolment or programme course.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.update_curriculum_version(
    p_university_id UUID,
    p_programme_id UUID,
    p_curriculum_version_id UUID,
    p_version_label TEXT,
    p_description TEXT,
    p_effective_from DATE,
    p_effective_to DATE
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_version_label TEXT;
    v_description TEXT;
    v_old_version_label TEXT;
    v_old_description TEXT;
    v_old_effective_from DATE;
    v_old_effective_to DATE;
    v_label_is_referenced BOOLEAN;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_university_id IS NULL
       OR p_programme_id IS NULL
       OR p_curriculum_version_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    v_version_label := NULLIF(BTRIM(p_version_label), '');
    v_description := NULLIF(BTRIM(p_description), '');

    IF v_version_label IS NULL
       OR LENGTH(v_version_label) > 50 THEN
        RAISE EXCEPTION
            'Version label is required and cannot exceed 50 characters.'
            USING ERRCODE = '22023';
    END IF;

    IF p_effective_from IS NULL THEN
        RAISE EXCEPTION
            'An effective start date is required.'
            USING ERRCODE = '22023';
    END IF;

    IF p_effective_to IS NOT NULL
       AND p_effective_to < p_effective_from THEN
        RAISE EXCEPTION
            'Effective end date cannot precede the start date.'
            USING ERRCODE = '22023';
    END IF;

    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme not found.'
            USING ERRCODE = 'P0002';
    END IF;

    PERFORM 1
    FROM public.departments AS department
    WHERE department.id = v_department_id
      AND department.university_id = p_university_id
      AND department.is_active = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active programme department not found.'
            USING ERRCODE = 'P0002';
    END IF;

    PERFORM 1
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
      AND programme.department_id = v_department_id
      AND programme.status = 'active'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active programme not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            v_department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION
            'You are not assigned to manage this department.'
            USING ERRCODE = '42501';
    END IF;

    SELECT
        curriculum.version_label,
        curriculum.description,
        curriculum.effective_from,
        curriculum.effective_to
    INTO
        v_old_version_label,
        v_old_description,
        v_old_effective_from,
        v_old_effective_to
    FROM public.curriculum_versions AS curriculum
    WHERE curriculum.id = p_curriculum_version_id
      AND curriculum.university_id = p_university_id
      AND curriculum.programme_id = p_programme_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Curriculum version not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_version_label IS DISTINCT FROM v_old_version_label THEN
        SELECT
            EXISTS (
                SELECT 1
                FROM public.programme_enrollments AS enrolment
                WHERE enrolment.university_id = p_university_id
                  AND enrolment.programme_id = p_programme_id
                  AND enrolment.curriculum_version_id =
                      p_curriculum_version_id
            )
            OR EXISTS (
                SELECT 1
                FROM public.programme_courses AS programme_course
                WHERE programme_course.university_id = p_university_id
                  AND programme_course.curriculum_version_id =
                      p_curriculum_version_id
            )
        INTO v_label_is_referenced;

        IF v_label_is_referenced THEN
            RAISE EXCEPTION
                'Version label cannot change after the version is referenced by an enrolment or programme course.'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    UPDATE public.curriculum_versions
    SET
        version_label = v_version_label,
        description = v_description,
        effective_from = p_effective_from,
        effective_to = p_effective_to
    WHERE id = p_curriculum_version_id
      AND university_id = p_university_id
      AND programme_id = p_programme_id;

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
        'curriculum_version_updated',
        'curriculum_version',
        p_curriculum_version_id,
        pg_catalog.jsonb_build_object(
            'old_version_label', v_old_version_label,
            'new_version_label', v_version_label,
            'old_description', v_old_description,
            'new_description', v_description,
            'old_effective_from', v_old_effective_from,
            'new_effective_from', p_effective_from,
            'old_effective_to', v_old_effective_to,
            'new_effective_to', p_effective_to
        )
    );

    RETURN p_curriculum_version_id;
END;
$function$;

-- =========================================================
-- 13. SET CURRENT CURRICULUM VERSION
-- Only an assigned Department Admin can change the current
-- version of an active programme.
-- Existing student enrolments remain unchanged.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.set_current_curriculum_version(
    p_university_id UUID,
    p_programme_id UUID,
    p_curriculum_version_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_previous_current_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_university_id IS NULL
       OR p_programme_id IS NULL
       OR p_curriculum_version_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Lock the department first.
    PERFORM 1
    FROM public.departments AS department
    WHERE department.id = v_department_id
      AND department.university_id = p_university_id
      AND department.is_active = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active programme department not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Lock the programme after the department.
    PERFORM 1
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
      AND programme.department_id = v_department_id
      AND programme.status = 'active'
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active programme not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            v_department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION
            'You are not assigned to manage this department.'
            USING ERRCODE = '42501';
    END IF;

    -- Lock and verify the selected curriculum version.
    PERFORM 1
    FROM public.curriculum_versions AS curriculum
    WHERE curriculum.id = p_curriculum_version_id
      AND curriculum.university_id = p_university_id
      AND curriculum.programme_id = p_programme_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Curriculum version not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Identify the version that is currently active.
    SELECT curriculum.id
    INTO v_previous_current_id
    FROM public.curriculum_versions AS curriculum
    WHERE curriculum.university_id = p_university_id
      AND curriculum.programme_id = p_programme_id
      AND curriculum.is_current = TRUE;

    -- Unset the previous current version.
    UPDATE public.curriculum_versions
    SET is_current = FALSE
    WHERE university_id = p_university_id
      AND programme_id = p_programme_id
      AND is_current = TRUE
      AND id <> p_curriculum_version_id;

    -- Set the selected version as current.
    UPDATE public.curriculum_versions
    SET is_current = TRUE
    WHERE id = p_curriculum_version_id
      AND university_id = p_university_id
      AND programme_id = p_programme_id;

    -- Record the action.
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
        'curriculum_version_set_current',
        'curriculum_version',
        p_curriculum_version_id,
        pg_catalog.jsonb_build_object(
            'previous_current_version_id', v_previous_current_id,
            'new_current_version_id', p_curriculum_version_id
        )
    );

    RETURN p_curriculum_version_id;
END;
$function$;

-- =========================================================
-- 14. FUNCTION PERMISSIONS
-- =========================================================

RESET ROLE;

REVOKE ALL ON FUNCTION app_private.create_curriculum_version(
    UUID, UUID, TEXT, DATE, DATE, TEXT
) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_private.list_curriculum_versions(
    UUID, UUID
) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_private.get_curriculum_version(
    UUID, UUID, UUID
) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_private.update_curriculum_version(
    UUID, UUID, UUID, TEXT, TEXT, DATE, DATE
) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_private.set_current_curriculum_version(
    UUID, UUID, UUID
) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION app_private.create_curriculum_version(
    UUID, UUID, TEXT, DATE, DATE, TEXT
) TO classroom_app;

GRANT EXECUTE ON FUNCTION app_private.list_curriculum_versions(
    UUID, UUID
) TO classroom_app;

GRANT EXECUTE ON FUNCTION app_private.get_curriculum_version(
    UUID, UUID, UUID
) TO classroom_app;

GRANT EXECUTE ON FUNCTION app_private.update_curriculum_version(
    UUID, UUID, UUID, TEXT, TEXT, DATE, DATE
) TO classroom_app;

GRANT EXECUTE ON FUNCTION app_private.set_current_curriculum_version(
    UUID, UUID, UUID
) TO classroom_app;

REVOKE CREATE ON SCHEMA app_private
FROM classroom_security_owner;

COMMIT;
