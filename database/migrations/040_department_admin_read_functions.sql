BEGIN;

-- =========================================================
-- Migration 040: Department Admin Read Functions
-- Depends on:
--   038_faculty_management.sql
--   039_department_admin_appointments_and_assignments.sql
--
-- Provides university-scoped read operations for
-- Department Admin appointments and department assignments.
-- =========================================================


-- ---------------------------------------------------------
-- 1. REQUIRED PERMISSIONS
-- ---------------------------------------------------------

GRANT EXECUTE ON FUNCTION app_private.current_user_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.current_university_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.has_university_role(TEXT, UUID, UUID)
TO classroom_security_owner;


-- Only these two department columns are missing.

GRANT SELECT (
    name,
    code
)
ON public.departments
TO classroom_security_owner;

GRANT SELECT (
    id,
    full_name,
    email,
    account_status
)
ON public.users
TO classroom_security_owner;


GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;


-- ---------------------------------------------------------
-- 2. LIST DEPARTMENT ADMIN APPOINTMENTS
-- Includes active and revoked appointments.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.list_department_admin_appointments(
    p_university_id UUID
)
RETURNS TABLE (
    appointment_id UUID,
    university_id UUID,
    user_id UUID,
    full_name VARCHAR(150),
    email VARCHAR(255),
    account_status VARCHAR(20),
    is_active BOOLEAN,
    appointed_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ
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
        a.id,
        a.university_id,
        a.user_id,
        u.full_name,
        u.email,
        u.account_status,
        a.is_active,
        a.appointed_at,
        a.revoked_at
    FROM public.department_admin_appointments AS a
    INNER JOIN public.users AS u
        ON u.id = a.user_id
    WHERE a.university_id = p_university_id
    ORDER BY
        a.appointed_at DESC,
        a.id;
END;
$function$;


-- ---------------------------------------------------------
-- 3. LIST DEPARTMENT ADMIN ASSIGNMENTS
-- Includes active and revoked assignments.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.list_department_admin_assignments(
    p_university_id UUID,
    p_appointment_id UUID
)
RETURNS TABLE (
    assignment_id UUID,
    appointment_id UUID,
    department_id UUID,
    department_name VARCHAR(200),
    department_code VARCHAR(50),
    department_is_active BOOLEAN,
    is_active BOOLEAN,
    assigned_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
BEGIN
    IF p_university_id IS NULL
       OR p_appointment_id IS NULL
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

    IF NOT EXISTS (
        SELECT 1
        FROM public.department_admin_appointments AS a
        WHERE a.id = p_appointment_id
          AND a.university_id = p_university_id
    ) THEN
        RAISE EXCEPTION 'Department Admin appointment not found.'
            USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    SELECT
        assignment.id,
        assignment.appointment_id,
        d.id,
        d.name,
        d.code,
        d.is_active,
        assignment.is_active,
        assignment.assigned_at,
        assignment.revoked_at
    FROM public.department_admin_department_assignments AS assignment
    INNER JOIN public.departments AS d
        ON d.id = assignment.department_id
       AND d.university_id = assignment.university_id
    WHERE assignment.university_id = p_university_id
      AND assignment.appointment_id = p_appointment_id
    ORDER BY
        assignment.assigned_at DESC,
        assignment.id;
END;
$function$;


-- ---------------------------------------------------------
-- 4. FUNCTION EXECUTION PERMISSIONS
-- ---------------------------------------------------------

REVOKE ALL ON FUNCTION
    app_private.list_department_admin_appointments(UUID)
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.list_department_admin_assignments(UUID, UUID)
FROM PUBLIC;


GRANT EXECUTE ON FUNCTION
    app_private.list_department_admin_appointments(UUID)
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.list_department_admin_assignments(UUID, UUID)
TO classroom_app;


RESET ROLE;

COMMIT;
