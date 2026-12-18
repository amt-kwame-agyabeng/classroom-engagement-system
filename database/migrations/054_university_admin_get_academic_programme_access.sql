BEGIN;

-- Temporarily allow the security owner to replace the function.
GRANT CREATE ON SCHEMA app_private TO classroom_security_owner;

SET ROLE classroom_security_owner;

CREATE OR REPLACE FUNCTION app_private.get_academic_programme(
    p_university_id uuid,
    p_programme_id uuid
)
RETURNS SETOF public.academic_programmes
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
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
      AND (
          COALESCE(
              app_private.has_university_role(
                  'university_admin',
                  p_university_id,
                  NULL
              ),
              FALSE
          )
          OR
          COALESCE(
              app_private.has_university_role(
                  'department_admin',
                  p_university_id,
                  programme.department_id
              ),
              FALSE
          )
      );
END;
$function$;

RESET ROLE;

-- Restore the original schema privilege.
REVOKE CREATE ON SCHEMA app_private FROM classroom_security_owner;

COMMIT;
