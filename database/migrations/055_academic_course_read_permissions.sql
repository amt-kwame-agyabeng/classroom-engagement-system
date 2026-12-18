BEGIN;

GRANT EXECUTE ON FUNCTION app_private.current_user_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.current_university_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.has_university_role(TEXT, UUID, UUID)
TO classroom_security_owner;

GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;

CREATE OR REPLACE FUNCTION app_private.get_academic_course(
    p_university_id UUID,
    p_course_id UUID
)
RETURNS TABLE(
    id UUID,
    university_id UUID,
    department_id UUID,
    course_code VARCHAR,
    title VARCHAR,
    description TEXT,
    credit_hours NUMERIC,
    is_active BOOLEAN,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_department_id UUID;
    v_is_university_admin BOOLEAN;
BEGIN
    IF app_private.current_user_id() IS NULL
       OR p_university_id IS NULL
       OR p_course_id IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid university or course context'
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

    SELECT course.department_id
    INTO v_department_id
    FROM public.academic_courses AS course
    WHERE course.id = p_course_id
      AND course.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- University Admin can view all courses.
    -- Department Admin can only view courses in their assigned department.
    IF NOT v_is_university_admin
       AND (
           v_department_id IS NULL
           OR NOT COALESCE(
               app_private.has_university_role(
                   'department_admin',
                   p_university_id,
                   v_department_id
               ),
               FALSE
           )
       )
    THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    SELECT
        course.id,
        course.university_id,
        course.department_id,
        course.course_code,
        course.title,
        course.description,
        course.credit_hours,
        course.is_active,
        course.created_at,
        course.updated_at
    FROM public.academic_courses AS course
    WHERE course.id = p_course_id
      AND course.university_id = p_university_id;
END;
$function$;


CREATE OR REPLACE FUNCTION app_private.list_academic_courses(
    p_university_id UUID,
    p_department_id UUID DEFAULT NULL,
    p_is_active BOOLEAN DEFAULT NULL
)
RETURNS TABLE(
    id UUID,
    university_id UUID,
    department_id UUID,
    course_code VARCHAR,
    title VARCHAR,
    description TEXT,
    credit_hours NUMERIC,
    is_active BOOLEAN,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_is_university_admin BOOLEAN;
    v_is_department_admin BOOLEAN;
BEGIN
    IF app_private.current_user_id() IS NULL
       OR p_university_id IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid university context'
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

    v_is_department_admin := COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            NULL
        ),
        FALSE
    );

    IF NOT v_is_university_admin
       AND NOT v_is_department_admin
    THEN
        RAISE EXCEPTION 'Not authorized to list academic courses'
            USING ERRCODE = '42501';
    END IF;

    -- Department Admin must specify their assigned department.
    IF NOT v_is_university_admin
       AND (
           p_department_id IS NULL
           OR NOT COALESCE(
               app_private.has_university_role(
                   'department_admin',
                   p_university_id,
                   p_department_id
               ),
               FALSE
           )
       )
    THEN
        RAISE EXCEPTION 'Not authorized to view courses for this department'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        course.id,
        course.university_id,
        course.department_id,
        course.course_code,
        course.title,
        course.description,
        course.credit_hours,
        course.is_active,
        course.created_at,
        course.updated_at
    FROM public.academic_courses AS course
    WHERE course.university_id = p_university_id
      AND (
          (
              v_is_university_admin
              AND (
                  p_department_id IS NULL
                  OR course.department_id = p_department_id
              )
          )
          OR (
              NOT v_is_university_admin
              AND course.department_id = p_department_id
          )
      )
      AND (
          p_is_active IS NULL
          OR course.is_active = p_is_active
      )
    ORDER BY
        course.course_code,
        course.title;
END;
$function$;

RESET ROLE;

REVOKE CREATE ON SCHEMA app_private
FROM classroom_security_owner;

COMMIT;
