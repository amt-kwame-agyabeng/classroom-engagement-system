BEGIN;

-- =========================================================
-- MIGRATION 048
-- Academic Year and Academic Period Management
-- =========================================================

-- ---------------------------------------------------------
-- 1. ACADEMIC YEAR TABLE ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    name,
    start_date,
    end_date,
    is_current,
    created_at
)
ON public.academic_years
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    name,
    start_date,
    end_date,
    is_current
)
ON public.academic_years
TO classroom_security_owner;

GRANT UPDATE (
    name,
    start_date,
    end_date,
    is_current
)
ON public.academic_years
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 2. ACADEMIC PERIOD TABLE ACCESS
-- ---------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    academic_year_id,
    academic_semester_id,
    start_date,
    end_date,
    status,
    created_at
)
ON public.academic_periods
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    academic_year_id,
    academic_semester_id,
    start_date,
    end_date,
    status
)
ON public.academic_periods
TO classroom_security_owner;

GRANT UPDATE (
    academic_year_id,
    academic_semester_id,
    start_date,
    end_date,
    status
)
ON public.academic_periods
TO classroom_security_owner;


-- ---------------------------------------------------------
-- 3. FUNCTION CREATION CONTEXT
-- ---------------------------------------------------------

GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;


-- =========================================================
-- 4. CREATE ACADEMIC YEAR
-- University Admin only.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.create_academic_year(
    p_university_id UUID,
    p_name TEXT,
    p_start_date DATE,
    p_end_date DATE,
    p_is_current BOOLEAN
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_name TEXT;
    v_academic_year_id UUID;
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
        RAISE EXCEPTION 'Not authorized to create academic years'
            USING ERRCODE = '42501';
    END IF;

    v_name := pg_catalog.btrim(p_name);

    IF v_name IS NULL
       OR v_name = ''
       OR pg_catalog.char_length(v_name) > 50
       OR p_start_date IS NULL
       OR p_end_date IS NULL
       OR p_end_date <= p_start_date
       OR p_is_current IS NULL
    THEN
        RAISE EXCEPTION 'Invalid academic year details'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO public.academic_years (
        university_id,
        name,
        start_date,
        end_date,
        is_current
    )
    VALUES (
        p_university_id,
        v_name,
        p_start_date,
        p_end_date,
        p_is_current
    )
    RETURNING id INTO v_academic_year_id;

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
        'academic_year_created',
        'academic_years',
        v_academic_year_id,
        pg_catalog.jsonb_build_object(
            'name', v_name,
            'start_date', p_start_date,
            'end_date', p_end_date,
            'is_current', p_is_current
        )
    );

    RETURN v_academic_year_id;
END;
$function$;


-- =========================================================
-- 5. LIST ACADEMIC YEARS
-- University Admin only.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.list_academic_years(
    p_university_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    name VARCHAR,
    start_date DATE,
    end_date DATE,
    is_current BOOLEAN,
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
        RAISE EXCEPTION 'Not authorized to list academic years'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        academic_year.id,
        academic_year.university_id,
        academic_year.name,
        academic_year.start_date,
        academic_year.end_date,
        academic_year.is_current,
        academic_year.created_at
    FROM public.academic_years AS academic_year
    WHERE academic_year.university_id = p_university_id
    ORDER BY academic_year.start_date DESC, academic_year.name;
END;
$function$;


-- =========================================================
-- 6. GET ACADEMIC YEAR
-- University Admin only.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.get_academic_year(
    p_university_id UUID,
    p_academic_year_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    name VARCHAR,
    start_date DATE,
    end_date DATE,
    is_current BOOLEAN,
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
       OR p_academic_year_id IS NULL
       OR p_university_id <> app_private.current_university_id()
       OR NOT app_private.has_university_role(
           'university_admin',
           p_university_id,
           NULL
       )
    THEN
        RAISE EXCEPTION 'Not authorized to view academic years'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        academic_year.id,
        academic_year.university_id,
        academic_year.name,
        academic_year.start_date,
        academic_year.end_date,
        academic_year.is_current,
        academic_year.created_at
    FROM public.academic_years AS academic_year
    WHERE academic_year.id = p_academic_year_id
      AND academic_year.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic year not found'
            USING ERRCODE = 'P0002';
    END IF;
END;
$function$;


-- =========================================================
-- 7. UPDATE ACADEMIC YEAR
-- University Admin only.
-- university_id is immutable.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.update_academic_year(
    p_university_id UUID,
    p_academic_year_id UUID,
    p_name TEXT,
    p_start_date DATE,
    p_end_date DATE,
    p_is_current BOOLEAN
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
       OR p_academic_year_id IS NULL
       OR p_university_id <> app_private.current_university_id()
       OR NOT app_private.has_university_role(
           'university_admin',
           p_university_id,
           NULL
       )
    THEN
        RAISE EXCEPTION 'Not authorized to update academic years'
            USING ERRCODE = '42501';
    END IF;

    v_name := pg_catalog.btrim(p_name);

    IF v_name IS NULL
       OR v_name = ''
       OR pg_catalog.char_length(v_name) > 50
       OR p_start_date IS NULL
       OR p_end_date IS NULL
       OR p_end_date <= p_start_date
       OR p_is_current IS NULL
    THEN
        RAISE EXCEPTION 'Invalid academic year details'
            USING ERRCODE = '22023';
    END IF;

    PERFORM 1
    FROM public.academic_years AS academic_year
    WHERE academic_year.id = p_academic_year_id
      AND academic_year.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic year not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.academic_periods AS academic_period
        WHERE academic_period.academic_year_id = p_academic_year_id
          AND academic_period.university_id = p_university_id
          AND (
              academic_period.start_date < p_start_date
              OR academic_period.end_date > p_end_date
          )
    ) THEN
        RAISE EXCEPTION
            'Updated academic year dates would exclude one or more academic periods'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.academic_years
    SET
        name = v_name,
        start_date = p_start_date,
        end_date = p_end_date,
        is_current = p_is_current
    WHERE id = p_academic_year_id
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
        'academic_year_updated',
        'academic_years',
        p_academic_year_id,
        pg_catalog.jsonb_build_object(
            'name', v_name,
            'start_date', p_start_date,
            'end_date', p_end_date,
            'is_current', p_is_current
        )
    );

    RETURN p_academic_year_id;
END;
$function$;


-- =========================================================
-- 8. CREATE ACADEMIC PERIOD
-- University Admin only.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.create_academic_period(
    p_university_id UUID,
    p_academic_year_id UUID,
    p_academic_semester_id UUID,
    p_start_date DATE,
    p_end_date DATE,
    p_status TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_status TEXT;
    v_year_start_date DATE;
    v_year_end_date DATE;
    v_academic_period_id UUID;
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
        RAISE EXCEPTION 'Not authorized to create academic periods'
            USING ERRCODE = '42501';
    END IF;

    v_status := pg_catalog.lower(pg_catalog.btrim(p_status));

    IF p_academic_year_id IS NULL
       OR p_academic_semester_id IS NULL
       OR p_start_date IS NULL
       OR p_end_date IS NULL
       OR p_end_date <= p_start_date
       OR v_status IS NULL
       OR v_status NOT IN ('upcoming', 'active', 'completed', 'cancelled')
    THEN
        RAISE EXCEPTION 'Invalid academic period details'
            USING ERRCODE = '22023';
    END IF;

    SELECT academic_year.start_date, academic_year.end_date
    INTO v_year_start_date, v_year_end_date
    FROM public.academic_years AS academic_year
    WHERE academic_year.id = p_academic_year_id
      AND academic_year.university_id = p_university_id
    FOR KEY SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic year not found for this university'
            USING ERRCODE = 'P0002';
    END IF;

    IF p_start_date < v_year_start_date
       OR p_end_date > v_year_end_date
    THEN
        RAISE EXCEPTION 'Academic period dates must fall within the academic year'
            USING ERRCODE = '22023';
    END IF;

    PERFORM 1
    FROM public.academic_semesters AS academic_semester
    WHERE academic_semester.id = p_academic_semester_id
      AND academic_semester.university_id = p_university_id
    FOR KEY SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic semester not found for this university'
            USING ERRCODE = 'P0002';
    END IF;

    INSERT INTO public.academic_periods (
        university_id,
        academic_year_id,
        academic_semester_id,
        start_date,
        end_date,
        status
    )
    VALUES (
        p_university_id,
        p_academic_year_id,
        p_academic_semester_id,
        p_start_date,
        p_end_date,
        v_status
    )
    RETURNING id INTO v_academic_period_id;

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
        'academic_period_created',
        'academic_periods',
        v_academic_period_id,
        pg_catalog.jsonb_build_object(
            'academic_year_id', p_academic_year_id,
            'academic_semester_id', p_academic_semester_id,
            'start_date', p_start_date,
            'end_date', p_end_date,
            'status', v_status
        )
    );

    RETURN v_academic_period_id;
END;
$function$;


-- =========================================================
-- 9. LIST ACADEMIC PERIODS
-- University Admin only.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.list_academic_periods(
    p_university_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    academic_year_id UUID,
    academic_year_name VARCHAR,
    academic_semester_id UUID,
    academic_semester_name VARCHAR,
    start_date DATE,
    end_date DATE,
    status VARCHAR,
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
        RAISE EXCEPTION 'Not authorized to list academic periods'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        academic_period.id,
        academic_period.university_id,
        academic_period.academic_year_id,
        academic_year.name,
        academic_period.academic_semester_id,
        academic_semester.name,
        academic_period.start_date,
        academic_period.end_date,
        academic_period.status,
        academic_period.created_at
    FROM public.academic_periods AS academic_period
    JOIN public.academic_years AS academic_year
      ON academic_year.id = academic_period.academic_year_id
     AND academic_year.university_id = academic_period.university_id
    JOIN public.academic_semesters AS academic_semester
      ON academic_semester.id = academic_period.academic_semester_id
     AND academic_semester.university_id = academic_period.university_id
    WHERE academic_period.university_id = p_university_id
    ORDER BY academic_period.start_date DESC, academic_year.name,
             academic_semester.semester_number;
END;
$function$;


-- =========================================================
-- 10. GET ACADEMIC PERIOD
-- University Admin only.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.get_academic_period(
    p_university_id UUID,
    p_academic_period_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    academic_year_id UUID,
    academic_year_name VARCHAR,
    academic_semester_id UUID,
    academic_semester_name VARCHAR,
    start_date DATE,
    end_date DATE,
    status VARCHAR,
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
       OR p_academic_period_id IS NULL
       OR p_university_id <> app_private.current_university_id()
       OR NOT app_private.has_university_role(
           'university_admin',
           p_university_id,
           NULL
       )
    THEN
        RAISE EXCEPTION 'Not authorized to view academic periods'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        academic_period.id,
        academic_period.university_id,
        academic_period.academic_year_id,
        academic_year.name,
        academic_period.academic_semester_id,
        academic_semester.name,
        academic_period.start_date,
        academic_period.end_date,
        academic_period.status,
        academic_period.created_at
    FROM public.academic_periods AS academic_period
    JOIN public.academic_years AS academic_year
      ON academic_year.id = academic_period.academic_year_id
     AND academic_year.university_id = academic_period.university_id
    JOIN public.academic_semesters AS academic_semester
      ON academic_semester.id = academic_period.academic_semester_id
     AND academic_semester.university_id = academic_period.university_id
    WHERE academic_period.id = p_academic_period_id
      AND academic_period.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic period not found'
            USING ERRCODE = 'P0002';
    END IF;
END;
$function$;


-- =========================================================
-- 11. UPDATE ACADEMIC PERIOD
-- University Admin only.
-- university_id is immutable.
-- =========================================================

CREATE OR REPLACE FUNCTION app_private.update_academic_period(
    p_university_id UUID,
    p_academic_period_id UUID,
    p_academic_year_id UUID,
    p_academic_semester_id UUID,
    p_start_date DATE,
    p_end_date DATE,
    p_status TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_status TEXT;
    v_year_start_date DATE;
    v_year_end_date DATE;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR p_university_id IS NULL
       OR p_academic_period_id IS NULL
       OR p_university_id <> app_private.current_university_id()
       OR NOT app_private.has_university_role(
           'university_admin',
           p_university_id,
           NULL
       )
    THEN
        RAISE EXCEPTION 'Not authorized to update academic periods'
            USING ERRCODE = '42501';
    END IF;

    v_status := pg_catalog.lower(pg_catalog.btrim(p_status));

    IF p_academic_year_id IS NULL
       OR p_academic_semester_id IS NULL
       OR p_start_date IS NULL
       OR p_end_date IS NULL
       OR p_end_date <= p_start_date
       OR v_status IS NULL
       OR v_status NOT IN ('upcoming', 'active', 'completed', 'cancelled')
    THEN
        RAISE EXCEPTION 'Invalid academic period details'
            USING ERRCODE = '22023';
    END IF;

    PERFORM 1
    FROM public.academic_periods AS academic_period
    WHERE academic_period.id = p_academic_period_id
      AND academic_period.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic period not found'
            USING ERRCODE = 'P0002';
    END IF;

    SELECT academic_year.start_date, academic_year.end_date
    INTO v_year_start_date, v_year_end_date
    FROM public.academic_years AS academic_year
    WHERE academic_year.id = p_academic_year_id
      AND academic_year.university_id = p_university_id
    FOR KEY SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic year not found for this university'
            USING ERRCODE = 'P0002';
    END IF;

    IF p_start_date < v_year_start_date
       OR p_end_date > v_year_end_date
    THEN
        RAISE EXCEPTION 'Academic period dates must fall within the academic year'
            USING ERRCODE = '22023';
    END IF;

    PERFORM 1
    FROM public.academic_semesters AS academic_semester
    WHERE academic_semester.id = p_academic_semester_id
      AND academic_semester.university_id = p_university_id
    FOR KEY SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Academic semester not found for this university'
            USING ERRCODE = 'P0002';
    END IF;

    UPDATE public.academic_periods
    SET
        academic_year_id = p_academic_year_id,
        academic_semester_id = p_academic_semester_id,
        start_date = p_start_date,
        end_date = p_end_date,
        status = v_status
    WHERE id = p_academic_period_id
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
        'academic_period_updated',
        'academic_periods',
        p_academic_period_id,
        pg_catalog.jsonb_build_object(
            'academic_year_id', p_academic_year_id,
            'academic_semester_id', p_academic_semester_id,
            'start_date', p_start_date,
            'end_date', p_end_date,
            'status', v_status
        )
    );

    RETURN p_academic_period_id;
END;
$function$;


RESET ROLE;

REVOKE CREATE ON SCHEMA app_private FROM classroom_security_owner;


-- ---------------------------------------------------------
-- 12. FUNCTION EXECUTION PERMISSIONS
-- ---------------------------------------------------------

REVOKE ALL ON FUNCTION app_private.create_academic_year(UUID, TEXT, DATE, DATE, BOOLEAN) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.list_academic_years(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.get_academic_year(UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.update_academic_year(UUID, UUID, TEXT, DATE, DATE, BOOLEAN) FROM PUBLIC;

REVOKE ALL ON FUNCTION app_private.create_academic_period(UUID, UUID, UUID, DATE, DATE, TEXT) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.list_academic_periods(UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.get_academic_period(UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.update_academic_period(UUID, UUID, UUID, UUID, DATE, DATE, TEXT) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION app_private.create_academic_year(UUID, TEXT, DATE, DATE, BOOLEAN) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.list_academic_years(UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.get_academic_year(UUID, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.update_academic_year(UUID, UUID, TEXT, DATE, DATE, BOOLEAN) TO classroom_app;

GRANT EXECUTE ON FUNCTION app_private.create_academic_period(UUID, UUID, UUID, DATE, DATE, TEXT) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.list_academic_periods(UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.get_academic_period(UUID, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.update_academic_period(UUID, UUID, UUID, UUID, DATE, DATE, TEXT) TO classroom_app;

COMMIT;
