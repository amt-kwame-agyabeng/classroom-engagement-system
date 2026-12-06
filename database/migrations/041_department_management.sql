BEGIN;

-- =========================================================
-- Migration 041: Department Management
-- Depends on:
--   002_academic_structure.sql
--   038_faculty_management.sql
--   039_department_admin_appointments_and_assignments.sql
--   040_department_admin_read_functions.sql
--
-- Provides controlled department management operations
-- for appointed Department Administrators.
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
-- 2. FACULTY READ ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    is_active
)
ON public.faculties
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 3. DEPARTMENT ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    faculty_id,
    name,
    code,
    description,
    is_active,
    created_at,
    updated_at
)
ON public.departments
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    faculty_id,
    name,
    code,
    description
)
ON public.departments
TO classroom_security_owner;

GRANT UPDATE (
    name,
    code,
    description,
    is_active,
    updated_at
)
ON public.departments
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 4. ACADEMIC ACTIVITY READ ACCESS
-- ---------------------------------------------------------
GRANT SELECT (
    id,
    university_id,
    department_id,
    status
)
ON public.academic_programmes
TO classroom_security_owner;

GRANT UPDATE (status)
ON public.academic_programmes
TO classroom_security_owner;

GRANT SELECT (
    id,
    university_id,
    department_id,
    is_active
)
ON public.academic_courses
TO classroom_security_owner;

GRANT UPDATE (is_active)
ON public.academic_courses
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


GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;


-- ---------------------------------------------------------
-- 6. CREATE DEPARTMENT
-- Automatically assigns the creating Department Admin.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.create_department(
    p_university_id UUID,
    p_faculty_id UUID,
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
    v_appointment_id UUID;
    v_department_id UUID;
    v_faculty_is_active BOOLEAN;
    v_name TEXT;
    v_code TEXT;
    v_description TEXT;
BEGIN
    v_actor_id := app_private.current_user_id();

    -- Verify Department Admin authorization.
    IF p_university_id IS NULL
       OR p_faculty_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'department_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Validate department details.
    v_name := NULLIF(BTRIM(p_name), '');
    v_code := NULLIF(BTRIM(p_code), '');
    v_description := NULLIF(BTRIM(p_description), '');

    IF v_name IS NULL OR LENGTH(v_name) < 2 OR LENGTH(v_name) > 200 THEN
        RAISE EXCEPTION 'Department name must contain between 2 and 200 characters.'
            USING ERRCODE = '22023';
    END IF;

    IF v_code IS NOT NULL AND LENGTH(v_code) > 50 THEN
        RAISE EXCEPTION 'Department code cannot exceed 50 characters.'
            USING ERRCODE = '22023';
    END IF;

    -- Lock and verify the faculty.
    -- Faculty is locked before the appointment.
    SELECT faculty.is_active
    INTO v_faculty_is_active
    FROM public.faculties AS faculty
    WHERE faculty.id = p_faculty_id
      AND faculty.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Faculty not found in this university.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT v_faculty_is_active THEN
        RAISE EXCEPTION 'Cannot create a department under an inactive faculty.'
            USING ERRCODE = '22023';
    END IF;

    -- Create the department first. If appointment verification
    -- fails below, the transaction rolls this insert back.
    INSERT INTO public.departments (
        university_id,
        faculty_id,
        name,
        code,
        description
    )
    VALUES (
        p_university_id,
        p_faculty_id,
        v_name,
        v_code,
        v_description
    )
    RETURNING id INTO v_department_id;

    -- Lock and verify the actor's active appointment after the
    -- department exists. This keeps appointment revocation safe
    -- when creation and revocation happen concurrently.
    SELECT appointment.id
    INTO v_appointment_id
    FROM public.department_admin_appointments AS appointment
    WHERE appointment.university_id = p_university_id
      AND appointment.user_id = v_actor_id
      AND appointment.is_active = TRUE
      AND appointment.revoked_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active Department Admin appointment not found.'
            USING ERRCODE = '42501';
    END IF;

    -- Automatically assign the creator to the new department.
    INSERT INTO public.department_admin_department_assignments (
        appointment_id,
        university_id,
        department_id,
        assigned_by
    )
    VALUES (
        v_appointment_id,
        p_university_id,
        v_department_id,
        v_actor_id
    );

    -- Record department creation.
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
        'administration',
        'department_created',
        'department',
        v_department_id,
        jsonb_build_object(
            'faculty_id', p_faculty_id,
            'name', v_name,
            'code', v_code
        )
    );

    -- Record automatic Department Admin assignment.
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
        'administration',
        'department_admin_assigned',
        'department_admin_department_assignment',
        v_department_id,
        jsonb_build_object(
            'appointment_id', v_appointment_id,
            'department_id', v_department_id,
            'automatic_assignment', TRUE
        )
    );

    RETURN v_department_id;
END;
$function$;


-- List departments currently assigned to the logged-in Department Admin.
-- Inactive departments are included so they can be reviewed and reactivated.
CREATE OR REPLACE FUNCTION app_private.list_departments(
    p_university_id UUID
)
RETURNS TABLE (
    department_id UUID,
    university_id UUID,
    faculty_id UUID,
    name VARCHAR(200),
    code VARCHAR(50),
    description TEXT,
    is_active BOOLEAN,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF p_university_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'department_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        department.id,
        department.university_id,
        department.faculty_id,
        department.name,
        department.code,
        department.description,
        department.is_active,
        department.created_at,
        department.updated_at
    FROM public.departments AS department
    JOIN public.department_admin_department_assignments AS assignment
      ON assignment.department_id = department.id
     AND assignment.university_id = department.university_id
    JOIN public.department_admin_appointments AS appointment
      ON appointment.id = assignment.appointment_id
     AND appointment.university_id = assignment.university_id
    WHERE department.university_id = p_university_id
      AND appointment.user_id = v_actor_id
      AND appointment.is_active = TRUE
      AND appointment.revoked_at IS NULL
      AND assignment.is_active = TRUE
      AND assignment.revoked_at IS NULL
    ORDER BY department.name;
END;
$function$;


-- Retrieve one department only when the logged-in Department Admin
-- has an active assignment to it. Inactive departments remain visible.
CREATE OR REPLACE FUNCTION app_private.get_department(
    p_university_id UUID,
    p_department_id UUID
)
RETURNS TABLE (
    department_id UUID,
    university_id UUID,
    faculty_id UUID,
    name VARCHAR(200),
    code VARCHAR(50),
    description TEXT,
    is_active BOOLEAN,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF p_university_id IS NULL
       OR p_department_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'department_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        department.id,
        department.university_id,
        department.faculty_id,
        department.name,
        department.code,
        department.description,
        department.is_active,
        department.created_at,
        department.updated_at
    FROM public.departments AS department
    JOIN public.department_admin_department_assignments AS assignment
      ON assignment.department_id = department.id
     AND assignment.university_id = department.university_id
    JOIN public.department_admin_appointments AS appointment
      ON appointment.id = assignment.appointment_id
     AND appointment.university_id = assignment.university_id
    WHERE department.id = p_department_id
      AND department.university_id = p_university_id
      AND appointment.user_id = v_actor_id
      AND appointment.is_active = TRUE
      AND appointment.revoked_at IS NULL
      AND assignment.is_active = TRUE
      AND assignment.revoked_at IS NULL;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department not found or you are not assigned to it.'
            USING ERRCODE = 'P0002';
    END IF;
END;
$function$;


-- Update the name, code, or description of an assigned department.
CREATE OR REPLACE FUNCTION app_private.update_department(
    p_university_id UUID,
    p_department_id UUID,
    p_changes JSONB
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_name TEXT;
    v_code TEXT;
    v_description TEXT;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF p_university_id IS NULL
       OR p_department_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_changes IS NULL OR jsonb_typeof(p_changes) <> 'object'
       OR p_changes = '{}'::JSONB
    THEN
        RAISE EXCEPTION 'Provide at least one department field to update.'
            USING ERRCODE = '22023';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM jsonb_object_keys(p_changes) AS item(key)
        WHERE item.key NOT IN ('name', 'code', 'description')
    ) THEN
        RAISE EXCEPTION 'Only name, code, and description can be updated.'
            USING ERRCODE = '22023';
    END IF;

    IF p_changes ? 'name'
       AND jsonb_typeof(p_changes->'name') <> 'string'
    THEN
        RAISE EXCEPTION 'Department name must be a string.'
            USING ERRCODE = '22023';
    END IF;

    IF p_changes ? 'code'
       AND jsonb_typeof(p_changes->'code') NOT IN ('string', 'null')
    THEN
        RAISE EXCEPTION 'Department code must be a string or null.'
            USING ERRCODE = '22023';
    END IF;

    IF p_changes ? 'description'
       AND jsonb_typeof(p_changes->'description') NOT IN ('string', 'null')
    THEN
        RAISE EXCEPTION 'Department description must be a string or null.'
            USING ERRCODE = '22023';
    END IF;

    IF p_changes ? 'name' THEN
        v_name := NULLIF(BTRIM(p_changes->>'name'), '');

        IF v_name IS NULL OR LENGTH(v_name) < 2 OR LENGTH(v_name) > 200 THEN
            RAISE EXCEPTION 'Department name must contain between 2 and 200 characters.'
                USING ERRCODE = '22023';
        END IF;
    END IF;

    IF p_changes ? 'code' THEN
        v_code := NULLIF(BTRIM(p_changes->>'code'), '');

        IF v_code IS NOT NULL AND LENGTH(v_code) > 50 THEN
            RAISE EXCEPTION 'Department code cannot exceed 50 characters.'
                USING ERRCODE = '22023';
        END IF;
    END IF;

    IF p_changes ? 'description' THEN
        v_description := NULLIF(BTRIM(p_changes->>'description'), '');
    END IF;

    -- Lock the department before checking the actor's assignment.
    SELECT department.id
    INTO v_department_id
    FROM public.departments AS department
    WHERE department.id = p_department_id
      AND department.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            p_department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION 'You are not assigned to manage this department.'
            USING ERRCODE = '42501';
    END IF;

    UPDATE public.departments
    SET
        name = CASE WHEN p_changes ? 'name' THEN v_name ELSE name END,
        code = CASE WHEN p_changes ? 'code' THEN v_code ELSE code END,
        description = CASE
            WHEN p_changes ? 'description' THEN v_description
            ELSE description
        END,
        updated_at = clock_timestamp()
    WHERE id = p_department_id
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
        'administration',
        'department_updated',
        'department',
        p_department_id,
        jsonb_build_object('changes', p_changes)
    );

    RETURN v_department_id;
END;
$function$;


-- Soft-deactivate an assigned department.
-- Active programmes and directly assigned active courses prevent deactivation.
CREATE OR REPLACE FUNCTION app_private.deactivate_department(
    p_university_id UUID,
    p_department_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_is_active BOOLEAN;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF p_university_id IS NULL
       OR p_department_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Lock the department to serialize changes to its status.
    SELECT department.id, department.is_active
    INTO v_department_id, v_is_active
    FROM public.departments AS department
    WHERE department.id = p_department_id
      AND department.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT v_is_active THEN
        RAISE EXCEPTION 'Department is already inactive.'
            USING ERRCODE = '22023';
    END IF;

    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            p_department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION 'You are not assigned to manage this department.'
            USING ERRCODE = '42501';
    END IF;

        -- Lock active programmes before checking their status.
    PERFORM programme.id
    FROM public.academic_programmes AS programme
    WHERE programme.university_id = p_university_id
      AND programme.department_id = p_department_id
    FOR UPDATE;

    IF EXISTS (
        SELECT 1
        FROM public.academic_programmes AS programme
        WHERE programme.university_id = p_university_id
          AND programme.department_id = p_department_id
          AND programme.status = 'active'
    ) THEN
        RAISE EXCEPTION 'Cannot deactivate a department with active academic programmes.'
            USING ERRCODE = '23514';
    END IF;

        -- Lock directly assigned courses before checking their status.
    PERFORM course.id
    FROM public.academic_courses AS course
    WHERE course.university_id = p_university_id
      AND course.department_id = p_department_id
    FOR UPDATE;

    IF EXISTS (
        SELECT 1
        FROM public.academic_courses AS course
        WHERE course.university_id = p_university_id
          AND course.department_id = p_department_id
          AND course.is_active = TRUE
    ) THEN
        RAISE EXCEPTION 'Cannot deactivate a department with active courses assigned directly to it.'
            USING ERRCODE = '23514';
    END IF;

    UPDATE public.departments
    SET
        is_active = FALSE,
        updated_at = clock_timestamp()
    WHERE id = p_department_id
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
        'administration',
        'department_deactivated',
        'department',
        p_department_id,
        '{}'::JSONB
    );

    RETURN v_department_id;
END;
$function$;


-- Reactivate an assigned department.
-- The parent faculty and at least one active Department Admin assignment
-- must both be valid.
CREATE OR REPLACE FUNCTION app_private.reactivate_department(
    p_university_id UUID,
    p_department_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_faculty_id UUID;
    v_faculty_is_active BOOLEAN;
    v_appointment_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF p_university_id IS NULL
       OR p_department_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'department_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'Department Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Lock the department before checking its faculty and assignments.
    SELECT department.id, department.faculty_id
    INTO v_department_id, v_faculty_id
    FROM public.departments AS department
    WHERE department.id = p_department_id
      AND department.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.departments AS department
        WHERE department.id = p_department_id
          AND department.university_id = p_university_id
          AND department.is_active = TRUE
    ) THEN
        RAISE EXCEPTION 'Department is already active.'
            USING ERRCODE = '22023';
    END IF;

    -- The faculty must still be active.
    SELECT faculty.is_active
    INTO v_faculty_is_active
    FROM public.faculties AS faculty
    WHERE faculty.id = v_faculty_id
      AND faculty.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND OR NOT v_faculty_is_active THEN
        RAISE EXCEPTION 'Cannot reactivate a department under an inactive or missing faculty.'
            USING ERRCODE = '23514';
    END IF;

    -- Lock and verify an active assignment belonging to this actor.
    SELECT appointment.id
    INTO v_appointment_id
    FROM public.department_admin_department_assignments AS assignment
    JOIN public.department_admin_appointments AS appointment
      ON appointment.id = assignment.appointment_id
     AND appointment.university_id = assignment.university_id
    WHERE assignment.university_id = p_university_id
      AND assignment.department_id = p_department_id
      AND assignment.is_active = TRUE
      AND assignment.revoked_at IS NULL
      AND appointment.user_id = v_actor_id
      AND appointment.is_active = TRUE
      AND appointment.revoked_at IS NULL
    ORDER BY appointment.id
    LIMIT 1
    FOR UPDATE OF assignment, appointment;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'You must have an active Department Admin assignment to reactivate this department.'
            USING ERRCODE = '42501';
    END IF;

    -- Reactivation requires at least one valid active assignment.
    -- The actor's verified assignment above satisfies this condition.

    UPDATE public.departments
    SET
        is_active = TRUE,
        updated_at = clock_timestamp()
    WHERE id = p_department_id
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
        'administration',
        'department_reactivated',
        'department',
        p_department_id,
        jsonb_build_object(
            'faculty_id', v_faculty_id,
            'appointment_id', v_appointment_id
        )
    );

    RETURN v_department_id;
END;
$function$;

-- ---------------------------------------------------------
-- 7. FUNCTION EXECUTION PERMISSIONS
-- ---------------------------------------------------------

REVOKE ALL ON FUNCTION app_private.create_department(UUID, UUID, TEXT, TEXT, TEXT)
FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_private.create_department(UUID, UUID, TEXT, TEXT, TEXT)
TO classroom_app;

REVOKE ALL ON FUNCTION app_private.list_departments(UUID)
FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_private.list_departments(UUID)
TO classroom_app;

REVOKE ALL ON FUNCTION app_private.get_department(UUID, UUID)
FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_private.get_department(UUID, UUID)
TO classroom_app;

REVOKE ALL ON FUNCTION app_private.update_department(UUID, UUID, JSONB)
FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_private.update_department(UUID, UUID, JSONB)
TO classroom_app;

REVOKE ALL ON FUNCTION app_private.deactivate_department(UUID, UUID)
FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_private.deactivate_department(UUID, UUID)
TO classroom_app;

REVOKE ALL ON FUNCTION app_private.reactivate_department(UUID, UUID)
FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_private.reactivate_department(UUID, UUID)
TO classroom_app;


RESET ROLE;

REVOKE CREATE ON SCHEMA app_private
FROM classroom_security_owner;

COMMIT;