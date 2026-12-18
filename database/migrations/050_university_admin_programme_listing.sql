BEGIN;

-- Required permissions for the security-definer function.
GRANT EXECUTE ON FUNCTION app_private.current_user_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.current_university_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.has_university_role(TEXT, UUID, UUID)
TO classroom_security_owner;

GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;

-- Allow University Admins to list all programmes.
-- Department Admins remain restricted to their assigned departments.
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
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_is_university_admin BOOLEAN;
BEGIN
    IF p_university_id IS NULL
       OR app_private.current_user_id() IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'University authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    v_is_university_admin := COALESCE(
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        ),
        FALSE
    );

    IF p_status IS NOT NULL
       AND p_status NOT IN ('active', 'inactive', 'archived')
    THEN
        RAISE EXCEPTION 'Invalid programme status.'
            USING ERRCODE = '22023';
    END IF;

    IF p_department_id IS NOT NULL
       AND NOT v_is_university_admin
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
      AND (
          v_is_university_admin
          OR COALESCE(
              app_private.has_university_role(
                  'department_admin',
                  p_university_id,
                  programme.department_id
              ),
              FALSE
          )
      )
    ORDER BY programme.created_at DESC;
END;
$function$;

RESET ROLE;

REVOKE CREATE ON SCHEMA app_private
FROM classroom_security_owner;

REVOKE ALL ON FUNCTION
    app_private.list_academic_programmes(UUID, UUID, TEXT)
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION
    app_private.list_academic_programmes(UUID, UUID, TEXT)
TO classroom_app;

COMMIT;
