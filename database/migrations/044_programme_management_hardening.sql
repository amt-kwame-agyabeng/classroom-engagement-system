BEGIN;

GRANT CREATE ON SCHEMA app_private TO classroom_security_owner;

-- =========================================================
-- Migration 044: Programme Management Hardening
--
-- Depends on:
--   041_department_management.sql
--   042_programme_enrollment_management.sql
--   043_programme_management.sql
--
-- Changes:
--   1. Standardise programme audit categories.
--   2. Treat NULL Department Admin authorisation as denied.
--   3. Use department-first locking during programme
--      reactivation to match department deactivation.
--
-- No existing academic data is modified or deleted.
-- =========================================================

SET ROLE classroom_security_owner;


-- ---------------------------------------------------------
-- 1. STANDARDISE PROGRAMME AUDIT CATEGORIES
-- ---------------------------------------------------------

-- Preserve the existing function definitions and change
-- only the audit category in each function.

DO $migration$
DECLARE
    v_function REGPROCEDURE;
    v_definition TEXT;
    v_updated_definition TEXT;

    v_functions REGPROCEDURE[] := ARRAY[
        'app_private.update_academic_programme(uuid,uuid,text,text,text,numeric,text)'::REGPROCEDURE,
        'app_private.deactivate_academic_programme(uuid,uuid)'::REGPROCEDURE,
        'app_private.archive_academic_programme(uuid,uuid)'::REGPROCEDURE
    ];
BEGIN
    FOREACH v_function IN ARRAY v_functions
    LOOP
        v_definition := pg_catalog.pg_get_functiondef(v_function);

        -- Each function must contain exactly one old category.
        IF pg_catalog.regexp_count(
            v_definition,
            'academic_management'
        ) <> 1 THEN
            RAISE EXCEPTION
                'Unexpected audit category count in function %',
                v_function;
        END IF;

        v_updated_definition := pg_catalog.replace(
            v_definition,
            'academic_management',
            'academic_configuration'
        );

        EXECUTE v_updated_definition;
    END LOOP;
END;
$migration$;


-- ---------------------------------------------------------
-- 2. HARDEN PROGRAMME RETRIEVAL AUTHORISATION
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.get_academic_programme(
    p_university_id UUID,
    p_programme_id UUID
)
RETURNS SETOF public.academic_programmes
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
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
      AND COALESCE(
          app_private.has_university_role(
              'department_admin',
              p_university_id,
              programme.department_id
          ),
          FALSE
      );
END;
$$;


-- ---------------------------------------------------------
-- 3. HARDEN PROGRAMME REACTIVATION LOCKING
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.reactivate_academic_programme(
    p_university_id UUID,
    p_programme_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
    v_actor_id UUID;
    v_current_university_id UUID;
    v_department_id UUID;
    v_department_is_active BOOLEAN;
    v_programme public.academic_programmes%ROWTYPE;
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

    -- First obtain the department ID without locking the
    -- programme. The department ID is not changed by the
    -- programme management operations.
    SELECT programme.department_id
    INTO v_department_id
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    -- Lock the department first. This matches the lock order
    -- used by deactivate_department.
    SELECT department.is_active
    INTO v_department_is_active
    FROM public.departments AS department
    WHERE department.id = v_department_id
      AND department.university_id = p_university_id
    FOR UPDATE;

    -- Then lock the programme.
    SELECT programme.*
    INTO v_programme
    FROM public.academic_programmes AS programme
    WHERE programme.id = p_programme_id
      AND programme.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            v_programme.department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION 'Department access denied'
            USING ERRCODE = '42501';
    END IF;

    IF v_programme.status = 'archived' THEN
        RAISE EXCEPTION 'Archived programmes cannot be reactivated';
    END IF;

    -- Preserve idempotent behaviour for already-active programmes.
    IF v_programme.status = 'active' THEN
        RETURN p_programme_id;
    END IF;

    IF v_department_is_active IS DISTINCT FROM TRUE THEN
        RAISE EXCEPTION
            'Programme department must be active before reactivation';
    END IF;

    UPDATE public.academic_programmes
    SET
        status = 'active',
        updated_at = pg_catalog.now()
    WHERE id = p_programme_id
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
        'academic_programme_reactivated',
        'academic_programme',
        p_programme_id,
        pg_catalog.jsonb_build_object(
            'previous_status', v_programme.status,
            'new_status', 'active'
        )
    );

    RETURN p_programme_id;
END;
$$;

RESET ROLE;

REVOKE CREATE ON SCHEMA app_private FROM classroom_security_owner;

COMMIT;
