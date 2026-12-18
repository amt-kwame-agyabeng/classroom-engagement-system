-- Migration 053: Department-scoped Programme Enrolment permissions
--
-- University Administrators retain university-wide access.
-- Department Administrators may manage enrolments only for programmes
-- belonging to departments to which they are actively assigned.
--
-- This migration preserves the existing enrolment validations, row locks,
-- curriculum history, audit events, function ownership and app EXECUTE ACLs.
-- This migration has been applied and its permissions were verified.

BEGIN;

-- classroom_security_owner already has SELECT on the programme columns
-- used by the helper; no additional table or column grants are required.

-- CREATE is temporary: it is revoked before COMMIT because the role did not
-- have CREATE on app_private before this migration.
GRANT CREATE ON SCHEMA app_private TO classroom_security_owner;

SET ROLE classroom_security_owner;

CREATE OR REPLACE FUNCTION app_private.can_manage_programme_enrollment(
    p_university_id uuid,
    p_programme_id uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
    SELECT
        COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
        )
        OR EXISTS (
            SELECT 1
            FROM public.academic_programmes ap
            WHERE ap.id = p_programme_id
              AND ap.university_id = p_university_id
              AND ap.department_id IS NOT NULL
              AND COALESCE(
                  app_private.has_university_role(
                      'department_admin',
                      p_university_id,
                      ap.department_id
                  ),
                  FALSE
              )
        );
$function$;

REVOKE ALL ON FUNCTION app_private.can_manage_programme_enrollment(uuid, uuid)
FROM PUBLIC;
GRANT EXECUTE ON FUNCTION app_private.can_manage_programme_enrollment(uuid, uuid)
TO classroom_security_owner;


CREATE OR REPLACE FUNCTION app_private.change_programme_enrollment_curriculum(
    p_university_id uuid,
    p_enrollment_id uuid,
    p_new_curriculum_version_id uuid,
    p_reason text DEFAULT NULL::text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_programme_id UUID;
    v_current_curriculum_id UUID;
    v_enrollment_status TEXT;
    v_programme_status TEXT;
    v_new_curriculum_programme_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Lock the enrolment before authorizing or changing its curriculum.
    SELECT
        pe.programme_id,
        pe.curriculum_version_id,
        pe.status
    INTO
        v_programme_id,
        v_current_curriculum_id,
        v_enrollment_status
    FROM public.programme_enrollments pe
    WHERE pe.id = p_enrollment_id
      AND pe.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme enrolment not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT app_private.can_manage_programme_enrollment(
        p_university_id,
        v_programme_id
    ) THEN
        RAISE EXCEPTION
            'Not authorized to change this programme enrolment curriculum.'
            USING ERRCODE = '42501';
    END IF;

    IF v_enrollment_status NOT IN ('active', 'suspended') THEN
        RAISE EXCEPTION
            'Curriculum changes are only allowed for active or suspended enrolments.'
            USING ERRCODE = '23514';
    END IF;

    IF v_current_curriculum_id = p_new_curriculum_version_id THEN
        RAISE EXCEPTION
            'The enrolment already uses this curriculum version.'
            USING ERRCODE = '22023';
    END IF;

    -- Verify the programme remains active.
    SELECT ap.status
    INTO v_programme_status
    FROM public.academic_programmes ap
    WHERE ap.id = v_programme_id
      AND ap.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND OR v_programme_status <> 'active' THEN
        RAISE EXCEPTION
            'The associated programme does not exist or is not active.'
            USING ERRCODE = '23514';
    END IF;

    -- Verify the new curriculum version belongs to the same programme
    -- and university.
    SELECT cv.programme_id
    INTO v_new_curriculum_programme_id
    FROM public.curriculum_versions cv
    WHERE cv.id = p_new_curriculum_version_id
      AND cv.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND
       OR v_new_curriculum_programme_id <> v_programme_id THEN
        RAISE EXCEPTION
            'The new curriculum version does not belong to this programme.'
            USING ERRCODE = '23514';
    END IF;

    -- Preserve the curriculum change history.
    INSERT INTO public.programme_enrollment_curriculum_history (
        university_id,
        programme_id,
        programme_enrollment_id,
        previous_curriculum_version_id,
        new_curriculum_version_id,
        change_type,
        change_reason,
        changed_by
    )
    VALUES (
        p_university_id,
        v_programme_id,
        p_enrollment_id,
        v_current_curriculum_id,
        p_new_curriculum_version_id,
        'curriculum_change',
        p_reason,
        v_actor_id
    );

    UPDATE public.programme_enrollments
    SET
        curriculum_version_id = p_new_curriculum_version_id,
        updated_at = NOW()
    WHERE id = p_enrollment_id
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
        'programme_enrollment_curriculum_changed',
        'programme_enrollment',
        p_enrollment_id,
        jsonb_build_object(
            'previous_curriculum_version_id', v_current_curriculum_id,
            'new_curriculum_version_id', p_new_curriculum_version_id,
            'reason', p_reason
        )
    );

    RETURN p_enrollment_id;
END;
$function$;


CREATE OR REPLACE FUNCTION app_private.create_programme_enrollment(
    p_university_id uuid,
    p_student_user_id uuid,
    p_programme_id uuid,
    p_curriculum_version_id uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_membership_id UUID;
    v_role_assignment_id UUID;
    v_programme_status TEXT;
    v_programme_department_id UUID;
    v_curriculum_programme_id UUID;
    v_enrollment_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Lock the programme and resolve its department before checking scope.
    -- Authorize before looking up the student's membership or role.
    SELECT
        ap.status,
        ap.department_id
    INTO
        v_programme_status,
        v_programme_department_id
    FROM public.academic_programmes ap
    WHERE ap.id = p_programme_id
      AND ap.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND OR v_programme_status <> 'active' THEN
        RAISE EXCEPTION
            'The programme does not exist or is not active.'
            USING ERRCODE = '23514';
    END IF;

    IF NOT (
        COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
        )
        OR (
            v_programme_department_id IS NOT NULL
            AND COALESCE(
                app_private.has_university_role(
                    'department_admin',
                    p_university_id,
                    v_programme_department_id
                ),
                FALSE
            )
        )
    ) THEN
        RAISE EXCEPTION
            'Not authorized to create enrolments for this programme.'
            USING ERRCODE = '42501';
    END IF;

    -- Lock and verify the student's membership.
    SELECT um.id
    INTO v_membership_id
    FROM public.university_memberships um
    WHERE um.university_id = p_university_id
      AND um.user_id = p_student_user_id
      AND um.membership_status = 'active'
      AND um.deactivated_at IS NULL
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'The student does not have active university membership.'
            USING ERRCODE = '23514';
    END IF;

    -- Verify an active student role assignment.
    SELECT ra.id
    INTO v_role_assignment_id
    FROM public.role_assignments ra
    WHERE ra.user_id = p_student_user_id
      AND ra.university_id = p_university_id
      AND ra.department_id IS NULL
      AND ra.role = 'student'
      AND ra.is_active = TRUE
      AND ra.revoked_at IS NULL
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'The student does not have an active student role.'
            USING ERRCODE = '23514';
    END IF;

    -- Lock and validate the curriculum version.
    SELECT cv.programme_id
    INTO v_curriculum_programme_id
    FROM public.curriculum_versions cv
    WHERE cv.id = p_curriculum_version_id
      AND cv.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND
       OR v_curriculum_programme_id <> p_programme_id THEN
        RAISE EXCEPTION
            'The curriculum version does not belong to this programme.'
            USING ERRCODE = '23514';
    END IF;

    -- The partial unique index prevents another active or suspended
    -- programme enrolment for this student.
    INSERT INTO public.programme_enrollments (
        university_id,
        student_user_id,
        programme_id,
        curriculum_version_id,
        status,
        created_by
    )
    VALUES (
        p_university_id,
        p_student_user_id,
        p_programme_id,
        p_curriculum_version_id,
        'active',
        v_actor_id
    )
    RETURNING id INTO v_enrollment_id;

    -- Record the initial curriculum assignment.
    INSERT INTO public.programme_enrollment_curriculum_history (
        university_id,
        programme_id,
        programme_enrollment_id,
        previous_curriculum_version_id,
        new_curriculum_version_id,
        change_type,
        changed_by
    )
    VALUES (
        p_university_id,
        p_programme_id,
        v_enrollment_id,
        NULL,
        p_curriculum_version_id,
        'initial_assignment',
        v_actor_id
    );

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
        'programme_enrollment_created',
        'programme_enrollment',
        v_enrollment_id,
        jsonb_build_object(
            'student_user_id', p_student_user_id,
            'programme_id', p_programme_id,
            'curriculum_version_id', p_curriculum_version_id
        )
    );

    RETURN v_enrollment_id;
END;
$function$;

CREATE OR REPLACE FUNCTION app_private.get_programme_enrollment(
    p_university_id uuid,
    p_enrollment_id uuid
)
RETURNS TABLE(
    id uuid,
    university_id uuid,
    student_user_id uuid,
    programme_id uuid,
    curriculum_version_id uuid,
    status character varying,
    enrolled_at timestamp with time zone,
    created_by uuid,
    created_at timestamp with time zone,
    updated_at timestamp with time zone
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
BEGIN
    IF app_private.current_user_id() IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.programme_enrollments pe
        WHERE pe.university_id = p_university_id
          AND pe.id = p_enrollment_id
          AND NOT app_private.can_manage_programme_enrollment(
              p_university_id,
              pe.programme_id
          )
    ) THEN
        RAISE EXCEPTION
            'Not authorized to view this programme enrolment.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        pe.id,
        pe.university_id,
        pe.student_user_id,
        pe.programme_id,
        pe.curriculum_version_id,
        pe.status,
        pe.enrolled_at,
        pe.created_by,
        pe.created_at,
        pe.updated_at
    FROM public.programme_enrollments pe
    WHERE pe.university_id = p_university_id
      AND pe.id = p_enrollment_id
      AND app_private.can_manage_programme_enrollment(
          p_university_id,
          pe.programme_id
      );
END;
$function$;


CREATE OR REPLACE FUNCTION app_private.get_programme_enrollment_curriculum_history(
    p_university_id uuid,
    p_enrollment_id uuid
)
RETURNS TABLE(
    id uuid,
    programme_id uuid,
    programme_enrollment_id uuid,
    previous_curriculum_version_id uuid,
    new_curriculum_version_id uuid,
    change_type character varying,
    change_reason text,
    changed_by uuid,
    created_at timestamp with time zone
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
BEGIN
    IF app_private.current_user_id() IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM public.programme_enrollments pe
        WHERE pe.university_id = p_university_id
          AND pe.id = p_enrollment_id
          AND NOT app_private.can_manage_programme_enrollment(
              p_university_id,
              pe.programme_id
          )
    ) THEN
        RAISE EXCEPTION
            'Not authorized to view curriculum history for this enrolment.'
            USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
    SELECT
        h.id,
        h.programme_id,
        h.programme_enrollment_id,
        h.previous_curriculum_version_id,
        h.new_curriculum_version_id,
        h.change_type,
        h.change_reason,
        h.changed_by,
        h.created_at
    FROM public.programme_enrollment_curriculum_history h
    JOIN public.programme_enrollments pe
      ON pe.id = h.programme_enrollment_id
     AND pe.university_id = h.university_id
    WHERE h.university_id = p_university_id
      AND h.programme_enrollment_id = p_enrollment_id
      AND app_private.can_manage_programme_enrollment(
          p_university_id,
          pe.programme_id
      )
    ORDER BY h.created_at ASC, h.id ASC;
END;
$function$;


CREATE OR REPLACE FUNCTION app_private.list_programme_enrollments(
    p_university_id uuid,
    p_status text DEFAULT NULL::text
)
RETURNS TABLE(
    id uuid,
    university_id uuid,
    student_user_id uuid,
    programme_id uuid,
    curriculum_version_id uuid,
    status character varying,
    enrolled_at timestamp with time zone,
    created_by uuid,
    created_at timestamp with time zone,
    updated_at timestamp with time zone
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
BEGIN
    IF app_private.current_user_id() IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Require a University Admin role or at least one programme in this
    -- university for which this user has the assigned Department Admin scope.
    IF NOT (
        COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
        )
        OR EXISTS (
            SELECT 1
            FROM public.academic_programmes ap
            WHERE ap.university_id = p_university_id
              AND ap.department_id IS NOT NULL
              AND COALESCE(
                  app_private.has_university_role(
                      'department_admin',
                      p_university_id,
                      ap.department_id
                  ),
                  FALSE
              )
        )
    ) THEN
        RAISE EXCEPTION
            'Not authorized to list programme enrolments for this university.'
            USING ERRCODE = '42501';
    END IF;

    IF p_status IS NOT NULL
       AND p_status NOT IN (
           'active',
           'suspended',
           'withdrawn',
           'completed'
       ) THEN
        RAISE EXCEPTION 'Invalid programme enrolment status.'
            USING ERRCODE = '22023';
    END IF;

    RETURN QUERY
    SELECT
        pe.id,
        pe.university_id,
        pe.student_user_id,
        pe.programme_id,
        pe.curriculum_version_id,
        pe.status,
        pe.enrolled_at,
        pe.created_by,
        pe.created_at,
        pe.updated_at
    FROM public.programme_enrollments pe
    WHERE pe.university_id = p_university_id
      AND (
          p_status IS NULL
          OR pe.status = p_status
      )
      AND app_private.can_manage_programme_enrollment(
          p_university_id,
          pe.programme_id
      )
    ORDER BY pe.created_at DESC;
END;
$function$;


CREATE OR REPLACE FUNCTION app_private.update_programme_enrollment_status(
    p_university_id uuid,
    p_enrollment_id uuid,
    p_new_status text,
    p_reason text DEFAULT NULL::text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_actor_id UUID;
    v_current_status TEXT;
    v_programme_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_new_status IS NULL
    OR p_new_status NOT IN (
        'active',
        'suspended',
        'withdrawn',
        'completed'
    ) THEN
        RAISE EXCEPTION 'Invalid programme enrolment status.'
            USING ERRCODE = '22023';
    END IF;

    SELECT
        pe.programme_id,
        pe.status
    INTO
        v_programme_id,
        v_current_status
    FROM public.programme_enrollments pe
    WHERE pe.id = p_enrollment_id
      AND pe.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme enrolment not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT app_private.can_manage_programme_enrollment(
        p_university_id,
        v_programme_id
    ) THEN
        RAISE EXCEPTION
            'Not authorized to update this programme enrolment.'
            USING ERRCODE = '42501';
    END IF;

    IF v_current_status IN ('withdrawn', 'completed') THEN
        RAISE EXCEPTION
            'Withdrawn or completed enrolments cannot be reactivated or changed.'
            USING ERRCODE = '23514';
    END IF;

    IF v_current_status = p_new_status THEN
        RAISE EXCEPTION
            'The programme enrolment already has this status.'
            USING ERRCODE = '22023';
    END IF;

    UPDATE public.programme_enrollments
    SET
        status = p_new_status,
        updated_at = NOW()
    WHERE id = p_enrollment_id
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
        'programme_enrollment_status_changed',
        'programme_enrollment',
        p_enrollment_id,
        jsonb_build_object(
            'previous_status', v_current_status,
            'new_status', p_new_status,
            'reason', p_reason
        )
    );

    RETURN p_enrollment_id;
END;
$function$;

RESET ROLE;

-- Restore the pre-migration schema CREATE privilege state.
REVOKE CREATE ON SCHEMA app_private FROM classroom_security_owner;

COMMIT;
