
BEGIN;

-- =========================================================
-- MIGRATION 046
-- Academic Course, Academic Semester and Programme Course
-- Management
-- =========================================================


-- ---------------------------------------------------------
-- 1. ACADEMIC COURSE ACCESS
-- ---------------------------------------------------------

-- Extend the existing SELECT permissions from migration 041.
GRANT SELECT (
    id,
    university_id,
    department_id,
    course_code,
    title,
    description,
    credit_hours,
    is_active,
    created_at,
    updated_at
)
ON public.academic_courses
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    department_id,
    course_code,
    title,
    description,
    credit_hours
)
ON public.academic_courses
TO classroom_security_owner;

GRANT UPDATE (
    course_code,
    title,
    description,
    credit_hours,
    is_active,
    updated_at
)
ON public.academic_courses
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 2. DEPARTMENT ACCESS
-- Preserve existing permissions from migration 041.
-- These additional grants are not required at this stage.
-- ---------------------------------------------------------


-- ---------------------------------------------------------
-- 3. AUDIT LOG ACCESS
-- Preserve the existing column-level INSERT permissions.
-- ---------------------------------------------------------
-- ---------------------------------------------------------
-- 3A. ACADEMIC SEMESTER ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    name,
    semester_number,
    created_at
)
ON public.academic_semesters
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    name,
    semester_number
)
ON public.academic_semesters
TO classroom_security_owner;

GRANT UPDATE (
    name,
    semester_number
)
ON public.academic_semesters
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 4. FUNCTION CREATION CONTEXT
-- ---------------------------------------------------------

GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;

-- Academic Course functions will be created below.


-- ---------------------------------------------------------
-- 5. CREATE ACADEMIC COURSE
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.create_academic_course(
    p_university_id UUID,
    p_department_id UUID,
    p_course_code TEXT,
    p_title TEXT,
    p_description TEXT DEFAULT NULL,
    p_credit_hours NUMERIC DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_active BOOLEAN;
    v_course_id UUID;
    v_course_code TEXT;
    v_title TEXT;
    v_description TEXT;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid university context'
            USING ERRCODE = '42501';
    END IF;

    v_course_code := pg_catalog.btrim(p_course_code);
    v_title := pg_catalog.btrim(p_title);
    v_description := NULLIF(
        pg_catalog.btrim(p_description),
        ''
    );

    IF v_course_code IS NULL
       OR v_course_code = ''
       OR pg_catalog.char_length(v_course_code) > 50
       OR v_title IS NULL
       OR v_title = ''
       OR pg_catalog.char_length(v_title) > 255
       OR (
           p_credit_hours IS NOT NULL
           AND p_credit_hours <= 0
       )
    THEN
        RAISE EXCEPTION 'Invalid academic course details'
            USING ERRCODE = '22023';
    END IF;

    -- University-wide courses can only be created
    -- by a University Admin.
    IF p_department_id IS NULL THEN
        IF NOT app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        ) THEN
            RAISE EXCEPTION 'Not authorized to create a university-wide course'
                USING ERRCODE = '42501';
        END IF;

    ELSE
        -- Department-specific courses can be created by
        -- a University Admin or an assigned Department Admin.
        IF NOT (
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            )
            OR
            app_private.has_university_role(
                'department_admin',
                p_university_id,
                p_department_id
            )
        ) THEN
            RAISE EXCEPTION 'Not authorized to create a course for this department'
                USING ERRCODE = '42501';
        END IF;

        -- Lock and validate the department.
        SELECT department.is_active
        INTO v_department_active
        FROM public.departments AS department
        WHERE department.id = p_department_id
          AND department.university_id = p_university_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Department not found'
                USING ERRCODE = 'P0002';
        END IF;

        IF v_department_active IS NOT TRUE THEN
            RAISE EXCEPTION 'Cannot create a course for an inactive department'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    INSERT INTO public.academic_courses (
        university_id,
        department_id,
        course_code,
        title,
        description,
        credit_hours
    )
    VALUES (
        p_university_id,
        p_department_id,
        v_course_code,
        v_title,
        v_description,
        p_credit_hours
    )
    RETURNING id INTO v_course_id;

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
        'academic_course_created',
        'academic_courses',
        v_course_id,
        pg_catalog.jsonb_build_object(
            'course_code', v_course_code,
            'title', v_title,
            'department_id', p_department_id,
            'credit_hours', p_credit_hours
        )
    );

    RETURN v_course_id;
END;
$function$;


-- ---------------------------------------------------------
-- 6. LIST ACADEMIC COURSES
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.list_academic_courses(
    p_university_id UUID,
    p_department_id UUID DEFAULT NULL,
    p_is_active BOOLEAN DEFAULT NULL
)
RETURNS TABLE (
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

    v_is_university_admin :=
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        );

    v_is_department_admin :=
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            NULL
        );

    IF NOT v_is_university_admin
       AND NOT v_is_department_admin
    THEN
        RAISE EXCEPTION 'Not authorized to list academic courses'
            USING ERRCODE = '42501';
    END IF;

    -- A Department Admin may only request a specific
    -- department if they are assigned to it.
    IF p_department_id IS NOT NULL
       AND NOT v_is_university_admin
       AND NOT app_private.has_university_role(
           'department_admin',
           p_university_id,
           p_department_id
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
          p_department_id IS NULL
          OR course.department_id = p_department_id
      )
      AND (
          v_is_university_admin
          OR course.department_id IS NULL
          OR app_private.has_university_role(
              'department_admin',
              p_university_id,
              course.department_id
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


-- ---------------------------------------------------------
-- 7. GET ACADEMIC COURSE
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.get_academic_course(
    p_university_id UUID,
    p_course_id UUID
)
RETURNS TABLE (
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

    v_is_university_admin :=
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        );

    -- Find the course within the requested university.
    SELECT course.department_id
    INTO v_department_id
    FROM public.academic_courses AS course
    WHERE course.id = p_course_id
      AND course.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- Department Admins may view university-wide courses
    -- and courses belonging to their assigned departments.
    IF NOT v_is_university_admin
       AND (
           NOT app_private.has_university_role(
               'department_admin',
               p_university_id,
               NULL
           )
           OR (
               v_department_id IS NOT NULL
               AND NOT app_private.has_university_role(
                   'department_admin',
                   p_university_id,
                   v_department_id
               )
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


-- ---------------------------------------------------------
-- 8. UPDATE ACADEMIC COURSE
-- university_id and department_id are immutable.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.update_academic_course(
    p_university_id UUID,
    p_course_id UUID,
    p_course_code TEXT,
    p_title TEXT,
    p_description TEXT,
    p_credit_hours NUMERIC
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_locked_department_id UUID;
    v_is_university_admin BOOLEAN;
    v_course_code TEXT;
    v_title TEXT;
    v_description TEXT;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_course_id IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid university or course context'
            USING ERRCODE = '42501';
    END IF;

    v_course_code := pg_catalog.btrim(p_course_code);
    v_title := pg_catalog.btrim(p_title);
    v_description := NULLIF(
        pg_catalog.btrim(p_description),
        ''
    );

    IF v_course_code IS NULL
       OR v_course_code = ''
       OR pg_catalog.char_length(v_course_code) > 50
       OR v_title IS NULL
       OR v_title = ''
       OR pg_catalog.char_length(v_title) > 255
       OR (
           p_credit_hours IS NOT NULL
           AND p_credit_hours <= 0
       )
    THEN
        RAISE EXCEPTION 'Invalid academic course details'
            USING ERRCODE = '22023';
    END IF;

    v_is_university_admin :=
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        );

    -- Read the immutable department association first.
    SELECT course.department_id
    INTO v_department_id
    FROM public.academic_courses AS course
    WHERE course.id = p_course_id
      AND course.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- University-wide courses can only be edited
    -- by a University Admin.
    IF v_department_id IS NULL THEN
        IF NOT v_is_university_admin THEN
            RAISE EXCEPTION 'Not authorized to update this academic course'
                USING ERRCODE = '42501';
        END IF;
    ELSE
        -- Lock department before course to preserve
        -- department-to-course lock ordering.
        SELECT department.id
        INTO v_locked_department_id
        FROM public.departments AS department
        WHERE department.id = v_department_id
          AND department.university_id = p_university_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Department not found'
                USING ERRCODE = 'P0002';
        END IF;

        IF NOT v_is_university_admin
           AND NOT app_private.has_university_role(
               'department_admin',
               p_university_id,
               v_department_id
           )
        THEN
            RAISE EXCEPTION 'Not authorized to update this academic course'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    -- Lock and revalidate the course.
    PERFORM 1
    FROM public.academic_courses AS course
    WHERE course.id = p_course_id
      AND course.university_id = p_university_id
      AND course.department_id IS NOT DISTINCT FROM v_department_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.academic_courses
    SET
        course_code = v_course_code,
        title = v_title,
        description = v_description,
        credit_hours = p_credit_hours,
        updated_at = pg_catalog.now()
    WHERE id = p_course_id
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
        'academic_course_updated',
        'academic_courses',
        p_course_id,
        pg_catalog.jsonb_build_object(
            'course_code', v_course_code,
            'title', v_title,
            'description', v_description,
            'credit_hours', p_credit_hours
        )
    );

    RETURN p_course_id;
END;
$function$;


-- ---------------------------------------------------------
-- 9. DEACTIVATE ACADEMIC COURSE
-- Existing curriculum assignments and course offerings
-- remain intact.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.deactivate_academic_course(
    p_university_id UUID,
    p_course_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_locked_department_id UUID;
    v_is_university_admin BOOLEAN;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_course_id IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid university or course context'
            USING ERRCODE = '42501';
    END IF;

    v_is_university_admin :=
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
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

    IF v_department_id IS NULL THEN
        IF NOT v_is_university_admin THEN
            RAISE EXCEPTION 'Not authorized to deactivate this academic course'
                USING ERRCODE = '42501';
        END IF;
    ELSE
        SELECT department.id
        INTO v_locked_department_id
        FROM public.departments AS department
        WHERE department.id = v_department_id
          AND department.university_id = p_university_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Department not found'
                USING ERRCODE = 'P0002';
        END IF;

        IF NOT v_is_university_admin
           AND NOT app_private.has_university_role(
               'department_admin',
               p_university_id,
               v_department_id
           )
        THEN
            RAISE EXCEPTION 'Not authorized to deactivate this academic course'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    PERFORM 1
    FROM public.academic_courses AS course
    WHERE course.id = p_course_id
      AND course.university_id = p_university_id
      AND course.department_id IS NOT DISTINCT FROM v_department_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.academic_courses
    SET
        is_active = FALSE,
        updated_at = pg_catalog.now()
    WHERE id = p_course_id
      AND university_id = p_university_id
      AND is_active = TRUE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course is already inactive'
            USING ERRCODE = '23514';
    END IF;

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
        'academic_course_deactivated',
        'academic_courses',
        p_course_id,
        pg_catalog.jsonb_build_object(
            'department_id', v_department_id
        )
    );

    RETURN p_course_id;
END;
$function$;


-- ---------------------------------------------------------
-- 10. REACTIVATE ACADEMIC COURSE
-- A department-specific course can only be reactivated
-- while its department is active.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.reactivate_academic_course(
    p_university_id UUID,
    p_course_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_locked_department_id UUID;
    v_department_active BOOLEAN;
    v_is_university_admin BOOLEAN;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_course_id IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid university or course context'
            USING ERRCODE = '42501';
    END IF;

    v_is_university_admin :=
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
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

    IF v_department_id IS NULL THEN
        IF NOT v_is_university_admin THEN
            RAISE EXCEPTION 'Not authorized to reactivate this academic course'
                USING ERRCODE = '42501';
        END IF;
    ELSE
        SELECT
            department.id,
            department.is_active
        INTO
            v_locked_department_id,
            v_department_active
        FROM public.departments AS department
        WHERE department.id = v_department_id
          AND department.university_id = p_university_id
        FOR UPDATE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Department not found'
                USING ERRCODE = 'P0002';
        END IF;

        IF v_department_active IS NOT TRUE THEN
            RAISE EXCEPTION 'Cannot reactivate a course belonging to an inactive department'
                USING ERRCODE = '23514';
        END IF;

        IF NOT v_is_university_admin
           AND NOT app_private.has_university_role(
               'department_admin',
               p_university_id,
               v_department_id
           )
        THEN
            RAISE EXCEPTION 'Not authorized to reactivate this academic course'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    PERFORM 1
    FROM public.academic_courses AS course
    WHERE course.id = p_course_id
      AND course.university_id = p_university_id
      AND course.department_id IS NOT DISTINCT FROM v_department_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.academic_courses
    SET
        is_active = TRUE,
        updated_at = pg_catalog.now()
    WHERE id = p_course_id
      AND university_id = p_university_id
      AND is_active = FALSE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course is already active'
            USING ERRCODE = '23514';
    END IF;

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
        'academic_course_reactivated',
        'academic_courses',
        p_course_id,
        pg_catalog.jsonb_build_object(
            'department_id', v_department_id
        )
    );

    RETURN p_course_id;
END;
$function$;


-- ---------------------------------------------------------
-- 11. ACADEMIC SEMESTER ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    name,
    semester_number,
    created_at
)
ON public.academic_semesters
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    name,
    semester_number
)
ON public.academic_semesters
TO classroom_security_owner;

GRANT UPDATE (
    name,
    semester_number
)
ON public.academic_semesters
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 12. CREATE ACADEMIC SEMESTER
-- University Admin only.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.create_academic_semester(
    p_university_id UUID,
    p_name TEXT,
    p_semester_number SMALLINT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_name TEXT;
    v_semester_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_university_id <> app_private.current_university_id()
       OR NOT app_private.has_university_role(
           'university_admin',
           p_university_id,
           NULL
       )
    THEN
        RAISE EXCEPTION 'Not authorized to create academic semesters'
            USING ERRCODE = '42501';
    END IF;

    v_name := pg_catalog.btrim(p_name);

    IF v_name IS NULL
       OR v_name = ''
       OR pg_catalog.char_length(v_name) > 100
       OR p_semester_number IS NULL
       OR p_semester_number <= 0
    THEN
        RAISE EXCEPTION 'Invalid academic semester details'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.academic_semesters (
        university_id,
        name,
        semester_number
    )
    VALUES (
        p_university_id,
        v_name,
        p_semester_number
    )
    RETURNING id INTO v_semester_id;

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
        'academic_semester_created',
        'academic_semesters',
        v_semester_id,
        pg_catalog.jsonb_build_object(
            'name', v_name,
            'semester_number', p_semester_number
        )
    );

    RETURN v_semester_id;
END;
$function$;


-- ---------------------------------------------------------
-- 13. LIST ACADEMIC SEMESTERS
-- University Admin only.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.list_academic_semesters(
    p_university_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    name VARCHAR,
    semester_number SMALLINT,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
BEGIN
    IF app_private.current_user_id() IS NULL
       OR p_university_id IS NULL
       OR p_university_id <> app_private.current_university_id()
       OR NOT app_private.has_university_role(
           'university_admin',
           p_university_id,
           NULL
       )
    THEN
        RAISE EXCEPTION 'Not authorized to list academic semesters'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        semester.id,
        semester.university_id,
        semester.name,
        semester.semester_number,
        semester.created_at
    FROM public.academic_semesters AS semester
    WHERE semester.university_id = p_university_id
    ORDER BY
        semester.semester_number,
        semester.name;
END;
$function$;


-- ---------------------------------------------------------
-- 14. GET ACADEMIC SEMESTER
-- University Admin only.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.get_academic_semester(
    p_university_id UUID,
    p_semester_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    name VARCHAR,
    semester_number SMALLINT,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
BEGIN
    IF app_private.current_user_id() IS NULL
       OR p_university_id IS NULL
       OR p_semester_id IS NULL
       OR p_university_id <> app_private.current_university_id()
       OR NOT app_private.has_university_role(
           'university_admin',
           p_university_id,
           NULL
       )
    THEN
        RAISE EXCEPTION 'Not authorized to view academic semesters'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        semester.id,
        semester.university_id,
        semester.name,
        semester.semester_number,
        semester.created_at
    FROM public.academic_semesters AS semester
    WHERE semester.id = p_semester_id
      AND semester.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic semester not found'
            USING ERRCODE = 'P0002';
    END IF;
END;
$function$;

-- ---------------------------------------------------------
-- 15. UPDATE ACADEMIC SEMESTER
-- University Admin only.
-- university_id is immutable.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.update_academic_semester(
    p_university_id UUID,
    p_semester_id UUID,
    p_name TEXT,
    p_semester_number SMALLINT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_name TEXT;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_semester_id IS NULL
       OR p_university_id <> app_private.current_university_id()
       OR NOT app_private.has_university_role(
           'university_admin',
           p_university_id,
           NULL
       )
    THEN
        RAISE EXCEPTION 'Not authorized to update academic semesters'
            USING ERRCODE = '42501';
    END IF;

    v_name := pg_catalog.btrim(p_name);

    IF v_name IS NULL
       OR v_name = ''
       OR pg_catalog.char_length(v_name) > 100
       OR p_semester_number IS NULL
       OR p_semester_number <= 0
    THEN
        RAISE EXCEPTION 'Invalid academic semester details'
            USING ERRCODE = '22023';
    END IF;

    PERFORM 1
    FROM public.academic_semesters AS semester
    WHERE semester.id = p_semester_id
      AND semester.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic semester not found'
            USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.academic_semesters
    SET
        name = v_name,
        semester_number = p_semester_number
    WHERE id = p_semester_id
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
        'academic_semester_updated',
        'academic_semesters',
        p_semester_id,
        pg_catalog.jsonb_build_object(
            'name', v_name,
            'semester_number', p_semester_number
        )
    );

    RETURN p_semester_id;
END;
$function$;

RESET ROLE;

-- ---------------------------------------------------------
-- 16. PROGRAMME COURSES ACCESS
-- ---------------------------------------------------------

-- Programme validation and locking.
GRANT SELECT (
    id,
    university_id,
    department_id,
    status
)
ON public.academic_programmes
TO classroom_security_owner;


-- Curriculum version validation and locking.
-- Extend the existing permissions from migration 045.
GRANT SELECT (
    id,
    university_id,
    programme_id,
    effective_from,
    is_current
)
ON public.curriculum_versions
TO classroom_security_owner;


-- Academic course validation.
-- SELECT permissions were granted earlier in this migration.


-- Academic semester validation.
GRANT SELECT (
    id,
    university_id,
    name,
    semester_number
)
ON public.academic_semesters
TO classroom_security_owner;


-- Programme course records.
GRANT SELECT (
    id,
    university_id,
    curriculum_version_id,
    academic_course_id,
    academic_semester_id,
    study_level,
    is_compulsory,
    created_at
)
ON public.programme_courses
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    curriculum_version_id,
    academic_course_id,
    academic_semester_id,
    study_level,
    is_compulsory
)
ON public.programme_courses
TO classroom_security_owner;

GRANT UPDATE (
    academic_semester_id,
    study_level,
    is_compulsory
)
ON public.programme_courses
TO classroom_security_owner;

GRANT DELETE
ON public.programme_courses
TO classroom_security_owner;

SET ROLE classroom_security_owner;


-- ---------------------------------------------------------
-- 17. ADD PROGRAMME COURSE
-- Department Admin assigned to the programme's department.
-- Current and future curriculum versions are editable.
-- Historical curriculum versions are read-only.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.add_programme_course(
    p_university_id UUID,
    p_programme_id UUID,
    p_curriculum_version_id UUID,
    p_academic_course_id UUID,
    p_academic_semester_id UUID,
    p_study_level SMALLINT,
    p_is_compulsory BOOLEAN DEFAULT TRUE
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_locked_department_id UUID;
    v_programme_status TEXT;
    v_version_effective_from DATE;
    v_version_is_current BOOLEAN;
    v_course_department_id UUID;
    v_course_active BOOLEAN;
    v_semester_id UUID;
    v_programme_course_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_programme_id IS NULL
       OR p_curriculum_version_id IS NULL
       OR p_academic_course_id IS NULL
       OR p_academic_semester_id IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid programme course context'
            USING ERRCODE = '42501';
    END IF;

    IF p_study_level IS NULL
       OR p_study_level <= 0
       OR p_is_compulsory IS NULL
    THEN
        RAISE EXCEPTION 'Invalid programme course details'
            USING ERRCODE = '22023';
    END IF;

    -- Find the programme's department before acquiring locks.
    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic programme not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- Lock order: department -> programme -> curriculum version.
    SELECT department.id
    INTO v_locked_department_id
    FROM public.departments AS department
    WHERE department.id = v_department_id
      AND department.university_id = p_university_id
      AND department.is_active = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department not found or inactive'
            USING ERRCODE = '23514';
    END IF;

    IF NOT app_private.has_university_role(
        'department_admin',
        p_university_id,
        v_department_id
    ) THEN
        RAISE EXCEPTION 'Not authorized to manage courses for this programme'
            USING ERRCODE = '42501';
    END IF;

    -- Lock and revalidate the programme.
    SELECT programme.status
    INTO v_programme_status
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
      AND programme.department_id = v_department_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic programme not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_programme_status <> 'active' THEN
        RAISE EXCEPTION 'Cannot add courses to an inactive or archived programme'
            USING ERRCODE = '23514';
    END IF;

    -- Lock the curriculum version FOR SHARE.
    -- This serializes with Migration 045 version-label updates.
    SELECT
        version.effective_from,
        version.is_current
    INTO
        v_version_effective_from,
        v_version_is_current
    FROM public.curriculum_versions AS version
    WHERE version.id = p_curriculum_version_id
      AND version.programme_id = p_programme_id
      AND version.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Curriculum version not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- Current versions are editable.
    -- Future versions are editable.
    -- Historical versions are read-only.
    IF v_version_is_current IS NOT TRUE
       AND v_version_effective_from <= CURRENT_DATE
    THEN
        RAISE EXCEPTION 'Historical curriculum versions cannot be modified'
            USING ERRCODE = '23514';
    END IF;

    -- Lock and validate the academic course.
    SELECT
        course.department_id,
        course.is_active
    INTO
        v_course_department_id,
        v_course_active
    FROM public.academic_courses AS course
    WHERE course.id = p_academic_course_id
      AND course.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_course_active IS NOT TRUE THEN
        RAISE EXCEPTION 'Inactive courses cannot be assigned to a curriculum'
            USING ERRCODE = '23514';
    END IF;

    IF v_course_department_id IS NOT NULL
       AND v_course_department_id <> v_department_id
    THEN
        RAISE EXCEPTION 'Course does not belong to this programme department'
            USING ERRCODE = '42501';
    END IF;

    -- Lock and validate the academic semester.
    SELECT semester.id
    INTO v_semester_id
    FROM public.academic_semesters AS semester
    WHERE semester.id = p_academic_semester_id
      AND semester.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic semester not found'
            USING ERRCODE = 'P0002';
    END IF;

    INSERT INTO public.programme_courses (
        university_id,
        curriculum_version_id,
        academic_course_id,
        academic_semester_id,
        study_level,
        is_compulsory
    )
    VALUES (
        p_university_id,
        p_curriculum_version_id,
        p_academic_course_id,
        p_academic_semester_id,
        p_study_level,
        p_is_compulsory
    )
    RETURNING id INTO v_programme_course_id;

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
        'programme_course_added',
        'programme_courses',
        v_programme_course_id,
        pg_catalog.jsonb_build_object(
            'programme_id', p_programme_id,
            'curriculum_version_id', p_curriculum_version_id,
            'academic_course_id', p_academic_course_id,
            'academic_semester_id', p_academic_semester_id,
            'study_level', p_study_level,
            'is_compulsory', p_is_compulsory
        )
    );

    RETURN v_programme_course_id;
END;
$function$;


-- ---------------------------------------------------------
-- 18. LIST PROGRAMME COURSES
-- Department Admin assigned to the programme's department.
-- Historical curriculum versions remain readable.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.list_programme_courses(
    p_university_id UUID,
    p_programme_id UUID,
    p_curriculum_version_id UUID
)
RETURNS TABLE (
    programme_course_id UUID,
    curriculum_version_id UUID,
    academic_course_id UUID,
    course_code VARCHAR,
    course_title VARCHAR,
    course_description TEXT,
    credit_hours NUMERIC,
    academic_semester_id UUID,
    academic_semester_name VARCHAR,
    semester_number SMALLINT,
    study_level SMALLINT,
    is_compulsory BOOLEAN,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_department_id UUID;
BEGIN
    IF app_private.current_user_id() IS NULL
       OR p_university_id IS NULL
       OR p_programme_id IS NULL
       OR p_curriculum_version_id IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid programme course context'
            USING ERRCODE = '42501';
    END IF;

    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic programme not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT app_private.has_university_role(
        'department_admin',
        p_university_id,
        v_department_id
    ) THEN
        RAISE EXCEPTION 'Not authorized to view courses for this programme'
            USING ERRCODE = '42501';
    END IF;

    -- Confirm that the requested curriculum version belongs
    -- to the requested programme.
    IF NOT EXISTS (
        SELECT 1
        FROM public.curriculum_versions AS version
        WHERE version.id = p_curriculum_version_id
          AND version.programme_id = p_programme_id
          AND version.university_id = p_university_id
    ) THEN
        RAISE EXCEPTION 'Curriculum version not found'
            USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    SELECT
        pc.id,
        pc.curriculum_version_id,
        pc.academic_course_id,
        course.course_code,
        course.title,
        course.description,
        course.credit_hours,
        pc.academic_semester_id,
        semester.name,
        semester.semester_number,
        pc.study_level,
        pc.is_compulsory,
        pc.created_at
    FROM public.programme_courses AS pc
    JOIN public.academic_courses AS course
      ON course.id = pc.academic_course_id
     AND course.university_id = pc.university_id
    JOIN public.academic_semesters AS semester
      ON semester.id = pc.academic_semester_id
     AND semester.university_id = pc.university_id
    WHERE pc.university_id = p_university_id
      AND pc.curriculum_version_id = p_curriculum_version_id
    ORDER BY
        pc.study_level,
        semester.semester_number,
        course.course_code;
END;
$function$;


-- ---------------------------------------------------------
-- 19. GET PROGRAMME COURSE
-- Department Admin assigned to the programme's department.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.get_programme_course(
    p_university_id UUID,
    p_programme_id UUID,
    p_curriculum_version_id UUID,
    p_programme_course_id UUID
)
RETURNS TABLE (
    programme_course_id UUID,
    curriculum_version_id UUID,
    academic_course_id UUID,
    course_code VARCHAR,
    course_title VARCHAR,
    course_description TEXT,
    credit_hours NUMERIC,
    academic_semester_id UUID,
    academic_semester_name VARCHAR,
    semester_number SMALLINT,
    study_level SMALLINT,
    is_compulsory BOOLEAN,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_department_id UUID;
BEGIN
    IF app_private.current_user_id() IS NULL
       OR p_university_id IS NULL
       OR p_programme_id IS NULL
       OR p_curriculum_version_id IS NULL
       OR p_programme_course_id IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid programme course context'
            USING ERRCODE = '42501';
    END IF;

    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic programme not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT app_private.has_university_role(
        'department_admin',
        p_university_id,
        v_department_id
    ) THEN
        RAISE EXCEPTION 'Not authorized to view courses for this programme'
            USING ERRCODE = '42501';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.curriculum_versions AS version
        WHERE version.id = p_curriculum_version_id
          AND version.programme_id = p_programme_id
          AND version.university_id = p_university_id
    ) THEN
        RAISE EXCEPTION 'Curriculum version not found'
            USING ERRCODE = 'P0002';
    END IF;

    RETURN QUERY
    SELECT
        pc.id,
        pc.curriculum_version_id,
        pc.academic_course_id,
        course.course_code,
        course.title,
        course.description,
        course.credit_hours,
        pc.academic_semester_id,
        semester.name,
        semester.semester_number,
        pc.study_level,
        pc.is_compulsory,
        pc.created_at
    FROM public.programme_courses AS pc
    JOIN public.academic_courses AS course
      ON course.id = pc.academic_course_id
     AND course.university_id = pc.university_id
    JOIN public.academic_semesters AS semester
      ON semester.id = pc.academic_semester_id
     AND semester.university_id = pc.university_id
    WHERE pc.id = p_programme_course_id
      AND pc.university_id = p_university_id
      AND pc.curriculum_version_id = p_curriculum_version_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme course not found'
            USING ERRCODE = 'P0002';
    END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION app_private.update_programme_course(
    p_university_id UUID,
    p_programme_id UUID,
    p_curriculum_version_id UUID,
    p_programme_course_id UUID,
    p_academic_semester_id UUID,
    p_study_level SMALLINT,
    p_is_compulsory BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_department_id UUID;
    v_version_effective_from DATE;
    v_version_is_current BOOLEAN;
    v_semester_university_id UUID;
    v_result_id UUID;
BEGIN
    IF app_private.current_user_id() IS NULL
       OR p_university_id IS NULL
       OR p_programme_id IS NULL
       OR p_curriculum_version_id IS NULL
       OR p_programme_course_id IS NULL
       OR p_academic_semester_id IS NULL
       OR p_study_level IS NULL
       OR p_study_level < 1
       OR p_is_compulsory IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid programme course update context'
            USING ERRCODE = '42501';
    END IF;

    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic programme not found'
            USING ERRCODE = 'P0002';
    END IF;

    PERFORM 1
    FROM public.departments AS department
    WHERE department.id = v_department_id
      AND department.university_id = p_university_id
      AND department.is_active = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department is not active'
            USING ERRCODE = '23514';
    END IF;

    IF NOT app_private.has_university_role(
        'department_admin',
        p_university_id,
        v_department_id
    ) THEN
        RAISE EXCEPTION 'Not authorized to manage this programme'
            USING ERRCODE = '42501';
    END IF;

    PERFORM 1
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
      AND programme.department_id = v_department_id
      AND programme.status = 'active'
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic programme is not active'
            USING ERRCODE = '23514';
    END IF;

    SELECT version.effective_from, version.is_current
    INTO v_version_effective_from, v_version_is_current
    FROM public.curriculum_versions AS version
    WHERE version.id = p_curriculum_version_id
      AND version.programme_id = p_programme_id
      AND version.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Curriculum version not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT v_version_is_current
       AND v_version_effective_from <= CURRENT_DATE
    THEN
        RAISE EXCEPTION 'Historical curriculum versions cannot be modified'
            USING ERRCODE = '23514';
    END IF;

    PERFORM 1
    FROM public.programme_courses AS programme_course
    WHERE programme_course.id = p_programme_course_id
      AND programme_course.university_id = p_university_id
      AND programme_course.curriculum_version_id = p_curriculum_version_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme course not found'
            USING ERRCODE = 'P0002';
    END IF;

    SELECT semester.university_id
    INTO v_semester_university_id
    FROM public.academic_semesters AS semester
    WHERE semester.id = p_academic_semester_id
    FOR SHARE;

    IF NOT FOUND
       OR v_semester_university_id <> p_university_id
    THEN
        RAISE EXCEPTION 'Academic semester not found for this university'
            USING ERRCODE = '23503';
    END IF;

    UPDATE public.programme_courses
    SET academic_semester_id = p_academic_semester_id,
        study_level = p_study_level,
        is_compulsory = p_is_compulsory
    WHERE id = p_programme_course_id
      AND university_id = p_university_id
      AND curriculum_version_id = p_curriculum_version_id
    RETURNING id INTO v_result_id;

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
        app_private.current_user_id(),
        'academic_configuration',
        'programme_course_updated',
        'programme_courses',
        v_result_id,
        jsonb_build_object(
            'programme_id', p_programme_id,
            'curriculum_version_id', p_curriculum_version_id,
            'academic_semester_id', p_academic_semester_id,
            'study_level', p_study_level,
            'is_compulsory', p_is_compulsory
        )
    );

    RETURN v_result_id;
END;
$function$;


CREATE OR REPLACE FUNCTION app_private.remove_programme_course(
    p_university_id UUID,
    p_programme_id UUID,
    p_curriculum_version_id UUID,
    p_programme_course_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_department_id UUID;
    v_version_effective_from DATE;
    v_version_is_current BOOLEAN;
    v_removed_id UUID;
    v_academic_course_id UUID;
BEGIN
    IF app_private.current_user_id() IS NULL
       OR p_university_id IS NULL
       OR p_programme_id IS NULL
       OR p_curriculum_version_id IS NULL
       OR p_programme_course_id IS NULL
       OR p_university_id <> app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid programme course removal context'
            USING ERRCODE = '42501';
    END IF;

    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic programme not found'
            USING ERRCODE = 'P0002';
    END IF;

    PERFORM 1
    FROM public.departments AS department
    WHERE department.id = v_department_id
      AND department.university_id = p_university_id
      AND department.is_active = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department is not active'
            USING ERRCODE = '23514';
    END IF;

    IF NOT app_private.has_university_role(
        'department_admin',
        p_university_id,
        v_department_id
    ) THEN
        RAISE EXCEPTION 'Not authorized to manage this programme'
            USING ERRCODE = '42501';
    END IF;

    PERFORM 1
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
      AND programme.department_id = v_department_id
      AND programme.status = 'active'
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic programme is not active'
            USING ERRCODE = '23514';
    END IF;

    SELECT version.effective_from, version.is_current
    INTO v_version_effective_from, v_version_is_current
    FROM public.curriculum_versions AS version
    WHERE version.id = p_curriculum_version_id
      AND version.programme_id = p_programme_id
      AND version.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Curriculum version not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT v_version_is_current
       AND v_version_effective_from <= CURRENT_DATE
    THEN
        RAISE EXCEPTION 'Historical curriculum versions cannot be modified'
            USING ERRCODE = '23514';
    END IF;

    SELECT
        programme_course.id,
        programme_course.academic_course_id
    INTO
        v_removed_id,
        v_academic_course_id
    FROM public.programme_courses AS programme_course
    WHERE programme_course.id = p_programme_course_id
      AND programme_course.university_id = p_university_id
      AND programme_course.curriculum_version_id = p_curriculum_version_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme course not found'
            USING ERRCODE = 'P0002';
    END IF;

    DELETE FROM public.programme_courses
    WHERE id = v_removed_id
      AND university_id = p_university_id
      AND curriculum_version_id = p_curriculum_version_id;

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
        app_private.current_user_id(),
        'academic_configuration',
        'programme_course_removed',
        'programme_courses',
        v_removed_id,
        jsonb_build_object(
            'programme_id', p_programme_id,
            'curriculum_version_id', p_curriculum_version_id,
            'academic_course_id', v_academic_course_id
        )
    );

    RETURN v_removed_id;
END;
$function$;

RESET ROLE;

REVOKE CREATE ON SCHEMA app_private FROM classroom_security_owner;

REVOKE ALL ON FUNCTION app_private.create_academic_course(UUID, UUID, TEXT, TEXT, TEXT, NUMERIC) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.list_academic_courses(UUID, UUID, BOOLEAN) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.get_academic_course(UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.update_academic_course(UUID, UUID, TEXT, TEXT, TEXT, NUMERIC) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.deactivate_academic_course(UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.reactivate_academic_course(UUID, UUID) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_private.create_academic_semester(UUID, TEXT, SMALLINT) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.list_academic_semesters(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.get_academic_semester(UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.update_academic_semester(UUID, UUID, TEXT, SMALLINT) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_private.add_programme_course(UUID, UUID, UUID, UUID, UUID, SMALLINT, BOOLEAN) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.list_programme_courses(UUID, UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.get_programme_course(UUID, UUID, UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.update_programme_course(UUID, UUID, UUID, UUID, UUID, SMALLINT, BOOLEAN) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.remove_programme_course(UUID, UUID, UUID, UUID) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION app_private.create_academic_course(UUID, UUID, TEXT, TEXT, TEXT, NUMERIC) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.list_academic_courses(UUID, UUID, BOOLEAN) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.get_academic_course(UUID, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.update_academic_course(UUID, UUID, TEXT, TEXT, TEXT, NUMERIC) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.deactivate_academic_course(UUID, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.reactivate_academic_course(UUID, UUID) TO classroom_app;

GRANT EXECUTE ON FUNCTION app_private.create_academic_semester(UUID, TEXT, SMALLINT) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.list_academic_semesters(UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.get_academic_semester(UUID, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.update_academic_semester(UUID, UUID, TEXT, SMALLINT) TO classroom_app;

GRANT EXECUTE ON FUNCTION app_private.add_programme_course(UUID, UUID, UUID, UUID, UUID, SMALLINT, BOOLEAN) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.list_programme_courses(UUID, UUID, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.get_programme_course(UUID, UUID, UUID, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.update_programme_course(UUID, UUID, UUID, UUID, UUID, SMALLINT, BOOLEAN) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.remove_programme_course(UUID, UUID, UUID, UUID) TO classroom_app;

COMMIT;