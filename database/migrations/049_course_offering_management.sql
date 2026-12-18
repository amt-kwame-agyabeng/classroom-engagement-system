BEGIN;
-- =========================================================
-- MIGRATION 049: COURSE OFFERING MANAGEMENT
-- =========================================================

-- ---------------------------------------------------------
-- 1. COURSE OFFERING TABLE ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id, university_id, academic_course_id, academic_period_id,
    offering_code, status, created_at, updated_at
)
ON public.course_offerings TO classroom_security_owner;

GRANT INSERT (
    university_id, academic_course_id, academic_period_id,
    offering_code, status
)
ON public.course_offerings TO classroom_security_owner;

GRANT UPDATE (
    offering_code, status, updated_at
)
ON public.course_offerings TO classroom_security_owner;


-- ---------------------------------------------------------
-- 2. OFFERING PROGRAMME TABLE ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id, university_id, course_offering_id, academic_course_id,
    curriculum_version_id, created_at
)
ON public.offering_programmes TO classroom_security_owner;

GRANT INSERT (
    university_id, course_offering_id, academic_course_id,
    curriculum_version_id
)
ON public.offering_programmes TO classroom_security_owner;


GRANT DELETE
ON public.offering_programmes TO classroom_security_owner;


-- ---------------------------------------------------------
-- 3. CLASS SECTION READ ACCESS FOR ASSOCIATION SAFEGUARD
-- ---------------------------------------------------------

GRANT SELECT (university_id, course_offering_id)
ON public.class_sections TO classroom_security_owner;

CREATE POLICY class_sections_security_owner_read_policy
ON public.class_sections
FOR SELECT
TO classroom_security_owner
USING (
    university_id = app_private.current_university_id()
);


-- ---------------------------------------------------------
-- 4. FUNCTION CREATION CONTEXT
-- ---------------------------------------------------------

GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;

-- =========================================================
-- 1. CREATE COURSE OFFERING
-- University Admin: any eligible course.
-- Department Admin: eligible courses in assigned department.
-- New offerings always start as planned.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.create_course_offering(
    p_university_id UUID,
    p_academic_course_id UUID,
    p_academic_period_id UUID,
    p_offering_code TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_course_department_id UUID;
    v_course_active BOOLEAN;
    v_period_status TEXT;
    v_offering_id UUID;
    v_is_university_admin BOOLEAN;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_academic_course_id IS NULL
       OR p_academic_period_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Invalid course offering context'
            USING ERRCODE = '42501';
    END IF;

    IF p_offering_code IS NOT NULL
       AND pg_catalog.length(pg_catalog.btrim(p_offering_code)) > 80
    THEN
        RAISE EXCEPTION 'Offering code cannot exceed 80 characters'
            USING ERRCODE = '22023';
    END IF;

    -- Lock and validate the academic course.
    SELECT course.department_id, course.is_active
    INTO v_course_department_id, v_course_active
    FROM public.academic_courses AS course
    WHERE course.id = p_academic_course_id
      AND course.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_course_active IS NOT TRUE THEN
        RAISE EXCEPTION 'Inactive courses cannot receive new offerings'
            USING ERRCODE = '23514';
    END IF;

    -- University Admins can manage all courses.
    v_is_university_admin := COALESCE(
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        ),
        FALSE
    );

    -- Department Admins can manage only courses assigned
    -- to their department. University-wide courses are
    -- restricted to University Admins.
    IF NOT v_is_university_admin THEN
        IF v_course_department_id IS NULL
           OR NOT COALESCE(
               app_private.has_university_role(
                   'department_admin',
                   p_university_id,
                   v_course_department_id
               ),
               FALSE
           )
        THEN
            RAISE EXCEPTION 'Not authorized to create an offering for this course'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    -- Lock and validate the academic period.
    SELECT period.status
    INTO v_period_status
    FROM public.academic_periods AS period
    WHERE period.id = p_academic_period_id
      AND period.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic period not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_period_status NOT IN ('upcoming', 'active') THEN
        RAISE EXCEPTION 'New offerings require an upcoming or active academic period'
            USING ERRCODE = '23514';
    END IF;

    INSERT INTO public.course_offerings (
        university_id,
        academic_course_id,
        academic_period_id,
        offering_code,
        status
    )
    VALUES (
        p_university_id,
        p_academic_course_id,
        p_academic_period_id,
        NULLIF(pg_catalog.btrim(p_offering_code), ''),
        'planned'
    )
    RETURNING id INTO v_offering_id;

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
        'course_offering_created',
        'course_offerings',
        v_offering_id,
        pg_catalog.jsonb_build_object(
            'academic_course_id', p_academic_course_id,
            'academic_period_id', p_academic_period_id,
            'offering_code', NULLIF(pg_catalog.btrim(p_offering_code), ''),
            'status', 'planned'
        )
    );

    RETURN v_offering_id;
END;
$function$;

ALTER FUNCTION app_private.create_course_offering(UUID, UUID, UUID, TEXT)
    OWNER TO classroom_security_owner;


-- =========================================================
-- 2. LIST COURSE OFFERINGS
-- University Admin: all offerings in the university.
-- Department Admin: offerings for assigned departments.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.list_course_offerings(
    p_university_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    academic_course_id UUID,
    course_code TEXT,
    course_title TEXT,
    academic_period_id UUID,
    period_start_date DATE,
    period_end_date DATE,
    period_status TEXT,
    offering_code TEXT,
    status TEXT,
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
    IF app_private.current_user_id() IS NULL
       OR p_university_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Invalid course offering context'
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

    -- A Department Admin must have at least one valid
    -- active department assignment, regardless of whether
    -- that department currently has academic courses.
    -- The role helper validates the assignment and department status.
    IF NOT v_is_university_admin
       AND NOT EXISTS (
           SELECT 1
           FROM public.departments AS department
           WHERE department.university_id = p_university_id
             AND department.is_active = TRUE
             AND app_private.has_university_role(
                 'department_admin',
                 p_university_id,
                 department.id
             )
       )
    THEN
        RAISE EXCEPTION 'Not authorized to list course offerings'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        offering.id,
        offering.university_id,
        offering.academic_course_id,
        course.course_code::TEXT,
        course.title::TEXT,
        offering.academic_period_id,
        period.start_date,
        period.end_date,
        period.status::TEXT,
        offering.offering_code::TEXT,
        offering.status::TEXT,
        offering.created_at,
        offering.updated_at
    FROM public.course_offerings AS offering
    JOIN public.academic_courses AS course
      ON course.id = offering.academic_course_id
     AND course.university_id = offering.university_id
    JOIN public.academic_periods AS period
      ON period.id = offering.academic_period_id
     AND period.university_id = offering.university_id
    WHERE offering.university_id = p_university_id
      AND (
          v_is_university_admin
          OR (
              course.department_id IS NOT NULL
              AND app_private.has_university_role(
                  'department_admin',
                  p_university_id,
                  course.department_id
              )
          )
      )
    ORDER BY
        period.start_date DESC,
        course.course_code,
        offering.created_at DESC;
END;
$function$;

ALTER FUNCTION app_private.list_course_offerings(UUID)
    OWNER TO classroom_security_owner;


-- =========================================================
-- 3. GET COURSE OFFERING
-- University Admin: any offering in the university.
-- Department Admin: offerings for assigned departments.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.get_course_offering(
    p_university_id UUID,
    p_offering_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    academic_course_id UUID,
    course_code TEXT,
    course_title TEXT,
    academic_period_id UUID,
    period_start_date DATE,
    period_end_date DATE,
    period_status TEXT,
    offering_code TEXT,
    status TEXT,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_course_department_id UUID;
    v_is_university_admin BOOLEAN;
BEGIN
    IF app_private.current_user_id() IS NULL
       OR p_university_id IS NULL
       OR p_offering_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
    THEN
        RAISE EXCEPTION 'Invalid course offering context'
            USING ERRCODE = '42501';
    END IF;

    SELECT course.department_id
    INTO v_course_department_id
    FROM public.course_offerings AS offering
    JOIN public.academic_courses AS course
      ON course.id = offering.academic_course_id
     AND course.university_id = offering.university_id
    WHERE offering.id = p_offering_id
      AND offering.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Course offering not found'
            USING ERRCODE = 'P0002';
    END IF;

    v_is_university_admin := COALESCE(
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        ),
        FALSE
    );

    IF NOT v_is_university_admin THEN
        IF v_course_department_id IS NULL
           OR NOT COALESCE(
               app_private.has_university_role(
                   'department_admin',
                   p_university_id,
                   v_course_department_id
               ),
               FALSE
           )
        THEN
            RAISE EXCEPTION 'Not authorized to view this course offering'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    RETURN QUERY
    SELECT
        offering.id,
        offering.university_id,
        offering.academic_course_id,
        course.course_code::TEXT,
        course.title::TEXT,
        offering.academic_period_id,
        period.start_date,
        period.end_date,
        period.status::TEXT,
        offering.offering_code::TEXT,
        offering.status::TEXT,
        offering.created_at,
        offering.updated_at
    FROM public.course_offerings AS offering
    JOIN public.academic_courses AS course
      ON course.id = offering.academic_course_id
     AND course.university_id = offering.university_id
    JOIN public.academic_periods AS period
      ON period.id = offering.academic_period_id
     AND period.university_id = offering.university_id
    WHERE offering.id = p_offering_id
      AND offering.university_id = p_university_id;
END;
$function$;

ALTER FUNCTION app_private.get_course_offering(UUID, UUID)
    OWNER TO classroom_security_owner;


-- =========================================================
-- 4. UPDATE COURSE OFFERING
-- University Admin: any offering in the university.
-- Department Admin: offerings for assigned departments.
-- Enforces controlled offering status transitions.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.update_course_offering(
    p_university_id UUID,
    p_offering_id UUID,
    p_offering_code TEXT,
    p_status TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_course_department_id UUID;
    v_current_status TEXT;
    v_new_status TEXT;
    v_current_offering_code TEXT;
    v_new_offering_code TEXT;
    v_is_university_admin BOOLEAN;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_offering_id IS NULL
       OR p_university_id IS DISTINCT FROM app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid course offering context'
            USING ERRCODE = '42501';
    END IF;

    v_new_status := pg_catalog.lower(pg_catalog.btrim(p_status));
    v_new_offering_code := NULLIF(
        pg_catalog.btrim(p_offering_code),
        ''
    );

    IF v_new_status IS NULL
       OR v_new_status NOT IN ('planned', 'active', 'completed', 'cancelled')
       OR (
           v_new_offering_code IS NOT NULL
           AND pg_catalog.char_length(v_new_offering_code) > 80
       )
    THEN
        RAISE EXCEPTION 'Invalid course offering details'
            USING ERRCODE = '22023';
    END IF;

    -- Lock the offering and retrieve its course department.
    SELECT
        course.department_id,
        offering.status,
        offering.offering_code
    INTO
        v_course_department_id,
        v_current_status,
        v_current_offering_code
    FROM public.course_offerings AS offering
    JOIN public.academic_courses AS course
      ON course.id = offering.academic_course_id
     AND course.university_id = offering.university_id
    WHERE offering.id = p_offering_id
      AND offering.university_id = p_university_id
    FOR UPDATE OF offering;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Course offering not found'
            USING ERRCODE = 'P0002';
    END IF;

    v_is_university_admin := COALESCE(
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        ),
        FALSE
    );

    IF NOT v_is_university_admin THEN
        IF v_course_department_id IS NULL
           OR NOT COALESCE(
               app_private.has_university_role(
                   'department_admin',
                   p_university_id,
                   v_course_department_id
               ),
               FALSE
           )
        THEN
            RAISE EXCEPTION 'Not authorized to update this course offering'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    -- Completed and cancelled offerings are immutable.
    IF v_current_status IN ('completed', 'cancelled') THEN
        RAISE EXCEPTION 'Completed or cancelled offerings cannot be modified'
            USING ERRCODE = '23514';
    END IF;
    -- Enforce the approved status transition rules.
    IF v_new_status IS DISTINCT FROM v_current_status
       AND NOT (
           (
               v_current_status = 'planned'
               AND v_new_status IN ('active', 'cancelled')
           )
           OR
           (
               v_current_status = 'active'
               AND v_new_status IN ('completed', 'cancelled')
           )
       )
    THEN
        RAISE EXCEPTION 'Invalid course offering status transition'
            USING ERRCODE = '23514';
    END IF;

    UPDATE public.course_offerings
    SET
        offering_code = v_new_offering_code,
        status = v_new_status,
        updated_at = NOW()
    WHERE id = p_offering_id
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
        'course_offering_updated',
        'course_offerings',
        p_offering_id,
        pg_catalog.jsonb_build_object(
            'previous_offering_code', v_current_offering_code,
            'new_offering_code', v_new_offering_code,
            'previous_status', v_current_status,
            'new_status', v_new_status
        )
    );

    RETURN p_offering_id;
END;
$function$;

ALTER FUNCTION app_private.update_course_offering(UUID, UUID, TEXT, TEXT)
    OWNER TO classroom_security_owner;

-- =========================================================
-- 5. ADD CURRICULUM ASSOCIATION
-- University Admin: any eligible course offering.
-- Department Admin: offerings for assigned departments.
-- Only active offerings and editable curriculum versions.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.add_offering_programme(
    p_university_id UUID,
    p_offering_id UUID,
    p_curriculum_version_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_academic_course_id UUID;
    v_course_department_id UUID;
    v_course_active BOOLEAN;
    v_offering_status TEXT;
    v_programme_id UUID;
    v_programme_department_id UUID;
    v_programme_status TEXT;
    v_version_effective_from DATE;
    v_version_is_current BOOLEAN;
    v_is_university_admin BOOLEAN;
    v_association_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_offering_id IS NULL
       OR p_curriculum_version_id IS NULL
       OR p_university_id IS DISTINCT FROM app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid curriculum association context'
            USING ERRCODE = '42501';
    END IF;

    -- Lock the offering and retrieve its course and status.
    SELECT
        offering.academic_course_id,
        offering.status
    INTO
        v_academic_course_id,
        v_offering_status
    FROM public.course_offerings AS offering
    WHERE offering.id = p_offering_id
      AND offering.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Course offering not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_offering_status NOT IN ('planned', 'active') THEN
        RAISE EXCEPTION 'Curriculum associations can only be added to planned or active offerings'
            USING ERRCODE = '23514';
    END IF;

    -- Retrieve the course and determine its department.
    SELECT
        course.department_id,
        course.is_active
    INTO
        v_course_department_id,
        v_course_active
    FROM public.academic_courses AS course
    WHERE course.id = v_academic_course_id
      AND course.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- Authorize the caller before validating curriculum details.
    v_is_university_admin := COALESCE(
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        ),
        FALSE
    );

    IF NOT v_is_university_admin THEN
        IF v_course_department_id IS NULL
           OR NOT COALESCE(
               app_private.has_university_role(
                   'department_admin',
                   p_university_id,
                   v_course_department_id
               ),
               FALSE
           )
        THEN
            RAISE EXCEPTION 'Not authorized to manage this curriculum association'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    IF v_course_active IS NOT TRUE THEN
        RAISE EXCEPTION 'Inactive courses cannot be associated with offerings'
            USING ERRCODE = '23514';
    END IF;

    -- Identify the programme and its department.
    SELECT
        version.programme_id,
        programme.department_id
    INTO
        v_programme_id,
        v_programme_department_id
    FROM public.curriculum_versions AS version
    JOIN public.academic_programmes AS programme
      ON programme.id = version.programme_id
     AND programme.university_id = version.university_id
    WHERE version.id = p_curriculum_version_id
      AND version.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Curriculum version not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- Lock and validate the programme's department.
    PERFORM 1
    FROM public.departments AS department
    WHERE department.id = v_programme_department_id
      AND department.university_id = p_university_id
      AND department.is_active = TRUE
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme department not found or inactive'
            USING ERRCODE = '23514';
    END IF;

    -- Lock and validate the programme.
    SELECT programme.status
    INTO v_programme_status
    FROM public.academic_programmes AS programme
    WHERE programme.id = v_programme_id
      AND programme.university_id = p_university_id
      AND programme.department_id = v_programme_department_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic programme not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_programme_status <> 'active' THEN
        RAISE EXCEPTION 'Cannot associate an offering with an inactive or archived programme'
            USING ERRCODE = '23514';
    END IF;

    -- Lock and validate the curriculum version.
    SELECT
        version.effective_from,
        version.is_current
    INTO
        v_version_effective_from,
        v_version_is_current
    FROM public.curriculum_versions AS version
    WHERE version.id = p_curriculum_version_id
      AND version.programme_id = v_programme_id
      AND version.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Curriculum version not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_version_is_current IS NOT TRUE
       AND v_version_effective_from <= CURRENT_DATE
    THEN
        RAISE EXCEPTION 'Historical curriculum versions cannot be modified'
            USING ERRCODE = '23514';
    END IF;

    -- A department-specific course must belong to the
    -- programme's department.
    IF v_course_department_id IS NOT NULL
       AND v_course_department_id <> v_programme_department_id
    THEN
        RAISE EXCEPTION 'Course does not belong to this programme department'
            USING ERRCODE = '42501';
    END IF;

    INSERT INTO public.offering_programmes (
        university_id,
        course_offering_id,
        academic_course_id,
        curriculum_version_id
    )
    VALUES (
        p_university_id,
        p_offering_id,
        v_academic_course_id,
        p_curriculum_version_id
    )
    RETURNING id INTO v_association_id;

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
        'offering_programme_added',
        'offering_programmes',
        v_association_id,
        pg_catalog.jsonb_build_object(
            'course_offering_id', p_offering_id,
            'academic_course_id', v_academic_course_id,
            'curriculum_version_id', p_curriculum_version_id,
            'programme_id', v_programme_id
        )
    );

    RETURN v_association_id;
END;
$function$;

ALTER FUNCTION app_private.add_offering_programme(UUID, UUID, UUID)
    OWNER TO classroom_security_owner;

-- =========================================================
-- 6. REMOVE CURRICULUM ASSOCIATION
-- University Admin: any eligible course offering.
-- Department Admin: offerings for assigned departments.
-- Only planned or active offerings can be modified.
-- Associations cannot be removed once class sections exist.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.remove_offering_programme(
    p_university_id UUID,
    p_association_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_offering_id UUID;
    v_academic_course_id UUID;
    v_curriculum_version_id UUID;
    v_course_department_id UUID;
    v_offering_status TEXT;
    v_is_university_admin BOOLEAN;
    v_deleted_association_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_association_id IS NULL
       OR p_university_id IS DISTINCT FROM app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid curriculum association context'
            USING ERRCODE = '42501';
    END IF;

    -- Identify the offering and course for this association.
    SELECT
        association.course_offering_id,
        association.academic_course_id,
        association.curriculum_version_id
    INTO
        v_offering_id,
        v_academic_course_id,
        v_curriculum_version_id
    FROM public.offering_programmes AS association
    WHERE association.id = p_association_id
      AND association.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Curriculum association not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- Lock the offering and retrieve its current status.
    SELECT offering.status
    INTO v_offering_status
    FROM public.course_offerings AS offering
    WHERE offering.id = v_offering_id
      AND offering.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Course offering not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_offering_status NOT IN ('planned', 'active') THEN
        RAISE EXCEPTION 'Curriculum associations can only be removed from planned or active offerings'
            USING ERRCODE = '23514';
    END IF;

    -- Retrieve the course department for authorization.
    SELECT course.department_id
    INTO v_course_department_id
    FROM public.academic_courses AS course
    WHERE course.id = v_academic_course_id
      AND course.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic course not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- University Admins can manage all eligible offerings.
    v_is_university_admin := COALESCE(
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        ),
        FALSE
    );

    -- Department Admins can manage only offerings for
    -- courses belonging to their assigned department.
    -- University-wide courses require a University Admin.
    IF NOT v_is_university_admin THEN
        IF v_course_department_id IS NULL
           OR NOT COALESCE(
               app_private.has_university_role(
                   'department_admin',
                   p_university_id,
                   v_course_department_id
               ),
               FALSE
           )
        THEN
            RAISE EXCEPTION 'Not authorized to remove this curriculum association'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    -- Preserve the curriculum context of existing class sections.
    IF EXISTS (
        SELECT 1
        FROM public.class_sections AS section
        WHERE section.course_offering_id = v_offering_id
          AND section.university_id = p_university_id
    )
    THEN
        RAISE EXCEPTION 'Curriculum associations cannot be removed after class sections have been created'
            USING ERRCODE = '23514';
    END IF;

    DELETE FROM public.offering_programmes
    WHERE id = p_association_id
      AND university_id = p_university_id
    RETURNING id INTO v_deleted_association_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Curriculum association not found'
            USING ERRCODE = 'P0002';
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
        'offering_programme_removed',
        'offering_programmes',
        p_association_id,
        pg_catalog.jsonb_build_object(
            'course_offering_id', v_offering_id,
            'academic_course_id', v_academic_course_id,
            'curriculum_version_id', v_curriculum_version_id,
            'association_id', p_association_id
        )
    );

    RETURN v_deleted_association_id;
END;
$function$;

ALTER FUNCTION app_private.remove_offering_programme(UUID, UUID)
    OWNER TO classroom_security_owner;

-- =========================================================
-- 7. LIST OFFERING CURRICULUM ASSOCIATIONS
-- University Admin: all eligible offerings.
-- Department Admin: offerings for assigned departments.
-- Returns an empty result when no associations exist.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.list_offering_programmes(
    p_university_id UUID,
    p_offering_id UUID
)
RETURNS TABLE (
    association_id UUID,
    course_offering_id UUID,
    academic_course_id UUID,
    curriculum_version_id UUID,
    version_label VARCHAR(50),
    version_description TEXT,
    effective_from DATE,
    effective_to DATE,
    is_current BOOLEAN,
    programme_id UUID,
    programme_name VARCHAR(255),
    programme_code VARCHAR(50),
    award_type VARCHAR(100),
    department_id UUID,
    department_name VARCHAR(200),
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
STABLE
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_course_department_id UUID;
    v_is_university_admin BOOLEAN;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_offering_id IS NULL
       OR p_university_id IS DISTINCT FROM app_private.current_university_id()
    THEN
        RAISE EXCEPTION 'Invalid course offering context'
            USING ERRCODE = '42501';
    END IF;

    -- Identify the offering's course department.
    SELECT course.department_id
    INTO v_course_department_id
    FROM public.course_offerings AS offering
    JOIN public.academic_courses AS course
      ON course.id = offering.academic_course_id
     AND course.university_id = offering.university_id
    WHERE offering.id = p_offering_id
      AND offering.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Course offering not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- University Admins can view all offerings.
    v_is_university_admin := COALESCE(
        app_private.has_university_role(
            'university_admin',
            p_university_id,
            NULL
        ),
        FALSE
    );

    -- Department Admins can view offerings for their assigned
    -- department. University-wide courses require University Admin.
    IF NOT v_is_university_admin THEN
        IF v_course_department_id IS NULL
           OR NOT COALESCE(
               app_private.has_university_role(
                   'department_admin',
                   p_university_id,
                   v_course_department_id
               ),
               FALSE
           )
        THEN
            RAISE EXCEPTION 'Not authorized to view these curriculum associations'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    RETURN QUERY
    SELECT
        association.id,
        association.course_offering_id,
        association.academic_course_id,
        version.id,
        version.version_label,
        version.description,
        version.effective_from,
        version.effective_to,
        version.is_current,
        programme.id,
        programme.name,
        programme.code,
        programme.award_type,
        department.id,
        department.name,
        association.created_at
    FROM public.offering_programmes AS association
    JOIN public.curriculum_versions AS version
      ON version.id = association.curriculum_version_id
     AND version.university_id = association.university_id
    JOIN public.academic_programmes AS programme
      ON programme.id = version.programme_id
     AND programme.university_id = version.university_id
    JOIN public.departments AS department
      ON department.id = programme.department_id
     AND department.university_id = programme.university_id
    WHERE association.course_offering_id = p_offering_id
      AND association.university_id = p_university_id
    ORDER BY
        programme.name,
        version.effective_from DESC,
        version.version_label;
END;
$function$;

ALTER FUNCTION app_private.list_offering_programmes(UUID, UUID)
    OWNER TO classroom_security_owner;
RESET ROLE;

REVOKE CREATE ON SCHEMA app_private
FROM classroom_security_owner;


-- =========================================================
-- FUNCTION EXECUTION PERMISSIONS
-- =========================================================

REVOKE ALL ON FUNCTION app_private.create_course_offering(UUID, UUID, UUID, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.list_course_offerings(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.get_course_offering(UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.update_course_offering(UUID, UUID, TEXT, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.add_offering_programme(UUID, UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.remove_offering_programme(UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.list_offering_programmes(UUID, UUID) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION app_private.create_course_offering(UUID, UUID, UUID, TEXT) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.list_course_offerings(UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.get_course_offering(UUID, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.update_course_offering(UUID, UUID, TEXT, TEXT) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.add_offering_programme(UUID, UUID, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.remove_offering_programme(UUID, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.list_offering_programmes(UUID, UUID) TO classroom_app;

COMMIT;
