
-- ============================================================
-- Migration 042: Programme Enrolment Management
--
-- Purpose:
--   1. Enrol eligible students into academic programmes.
--   2. Associate each enrolment with a specific curriculum version.
--   3. Manage programme enrolment status.
--   4. Preserve curriculum version change history.
--   5. Restrict management to authorised University Admins.
--
-- Business rules:
--   - Students must have active university membership.
--   - Students must have an active student role assignment.
--   - A student may have only one active/suspended
--     programme enrolment per university.
--   - Suspended enrolments prevent a new enrolment.
--   - Withdrawn/completed records remain as history.
--   - Curriculum changes require University Admin authority.
--   - Programme enrolment does not enrol students into classes.
--
-- All privileged operations use SECURITY DEFINER functions
-- owned by classroom_security_owner.
-- ============================================================

BEGIN;

-- Supports composite foreign keys that ensure a curriculum
-- version belongs to the exact programme and university.
ALTER TABLE public.curriculum_versions
    ADD CONSTRAINT curriculum_versions_id_programme_university_unique
    UNIQUE (id, programme_id, university_id);

-- ------------------------------------------------------------
-- 1. PROGRAMME ENROLMENTS
-- ------------------------------------------------------------

CREATE TABLE public.programme_enrollments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    university_id UUID NOT NULL,

    student_user_id UUID NOT NULL,

    programme_id UUID NOT NULL,

    curriculum_version_id UUID NOT NULL,

    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (
            status IN (
                'active',
                'suspended',
                'withdrawn',
                'completed'
            )
        ),

    enrolled_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    created_by UUID NOT NULL
        REFERENCES public.users(id)
        ON DELETE RESTRICT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    -- University relationship.
    CONSTRAINT programme_enrollments_university_fk
        FOREIGN KEY (university_id)
        REFERENCES public.universities(id)
        ON DELETE RESTRICT,

    -- Student must have a university membership record.
    CONSTRAINT programme_enrollments_membership_fk
        FOREIGN KEY (university_id, student_user_id)
        REFERENCES public.university_memberships(
            university_id,
            user_id
        )
        ON DELETE RESTRICT,

    -- Programme must belong to the same university.
    CONSTRAINT programme_enrollments_programme_fk
        FOREIGN KEY (programme_id, university_id)
        REFERENCES public.academic_programmes(
            id,
            university_id
        )
        ON DELETE RESTRICT,

    CONSTRAINT programme_enrollments_curriculum_fk
        FOREIGN KEY (
            curriculum_version_id,
            programme_id,
            university_id
        )
        REFERENCES public.curriculum_versions (
            id,
            programme_id,
            university_id
        )
        ON DELETE RESTRICT,

    -- Supports composite references from history.
    CONSTRAINT programme_enrollments_id_university_unique
        UNIQUE (id, university_id),

    CONSTRAINT programme_enrollments_id_programme_university_unique
        UNIQUE (id, programme_id, university_id)
);


-- One active or suspended programme enrolment per student
-- within a university.
CREATE UNIQUE INDEX programme_enrollments_one_current_idx
    ON public.programme_enrollments (
        university_id,
        student_user_id
    )
    WHERE status IN ('active', 'suspended');

CREATE INDEX programme_enrollments_student_idx
    ON public.programme_enrollments (
        university_id,
        student_user_id
    );

CREATE INDEX programme_enrollments_programme_idx
    ON public.programme_enrollments (
        university_id,
        programme_id
    );

CREATE INDEX programme_enrollments_status_idx
    ON public.programme_enrollments (
        university_id,
        status
    );

COMMENT ON TABLE public.programme_enrollments IS
'Records a student''s enrolment in an academic programme and the curriculum version assigned to that enrolment. Separate from class enrolments.';


-- ------------------------------------------------------------
-- 2. PROGRAMME ENROLMENT CURRICULUM HISTORY
-- ------------------------------------------------------------

CREATE TABLE public.programme_enrollment_curriculum_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    university_id UUID NOT NULL,

    programme_enrollment_id UUID NOT NULL,

    previous_curriculum_version_id UUID,

    new_curriculum_version_id UUID NOT NULL,

    programme_id UUID NOT NULL,

    change_type VARCHAR(30) NOT NULL
        CHECK (
            change_type IN (
                'initial_assignment',
                'curriculum_change'
            )
        ),

    change_reason TEXT,

    changed_by UUID NOT NULL
        REFERENCES public.users(id)
        ON DELETE RESTRICT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

CONSTRAINT programme_enrollment_history_enrollment_fk
    FOREIGN KEY (
        programme_enrollment_id,
        programme_id,
        university_id
    )
    REFERENCES public.programme_enrollments (
        id,
        programme_id,
        university_id
    )
    ON DELETE RESTRICT,

CONSTRAINT programme_enrollment_history_previous_curriculum_fk
    FOREIGN KEY (
        previous_curriculum_version_id,
        programme_id,
        university_id
    )
    REFERENCES public.curriculum_versions (
        id,
        programme_id,
        university_id
    )
    ON DELETE RESTRICT,

CONSTRAINT programme_enrollment_history_new_curriculum_fk
    FOREIGN KEY (
        new_curriculum_version_id,
        programme_id,
        university_id
    )
    REFERENCES public.curriculum_versions (
        id,
        programme_id,
        university_id
    )
    ON DELETE RESTRICT,

    CONSTRAINT programme_enrollment_history_type_check
        CHECK (
            (
                change_type = 'initial_assignment'
                AND previous_curriculum_version_id IS NULL
            )
            OR
            (
                change_type = 'curriculum_change'
                AND previous_curriculum_version_id IS NOT NULL
                AND previous_curriculum_version_id
                    <> new_curriculum_version_id
            )
        )
);

CREATE INDEX programme_enrollment_history_enrollment_idx
    ON public.programme_enrollment_curriculum_history (
        programme_enrollment_id,
        created_at
    );

COMMENT ON TABLE public.programme_enrollment_curriculum_history IS
'Preserves the initial curriculum assignment and all subsequent authorised curriculum changes for programme enrolments.';


-- ------------------------------------------------------------
-- 3. SECURITY-OWNER PERMISSIONS
-- ------------------------------------------------------------

-- Existing membership information.
GRANT SELECT (
    id,
    university_id,
    user_id,
    membership_status,
    deactivated_at
)
ON public.university_memberships
TO classroom_security_owner;

-- Existing student role assignments.
GRANT SELECT (
    id,
    user_id,
    university_id,
    department_id,
    role,
    is_active,
    revoked_at
)
ON public.role_assignments
TO classroom_security_owner;

-- Academic programme validation.
GRANT SELECT (
    id,
    university_id,
    status
)
ON public.academic_programmes
TO classroom_security_owner;

-- Curriculum version validation.
GRANT SELECT (
    id,
    university_id,
    programme_id
)
ON public.curriculum_versions
TO classroom_security_owner;

-- Required for SELECT ... FOR SHARE row locking.
GRANT UPDATE (id)
ON public.university_memberships
TO classroom_security_owner;

GRANT UPDATE (id)
ON public.academic_programmes
TO classroom_security_owner;

GRANT UPDATE (id)
ON public.curriculum_versions
TO classroom_security_owner;

-- Programme enrolment access.
GRANT SELECT (
    id,
    university_id,
    student_user_id,
    programme_id,
    curriculum_version_id,
    status,
    enrolled_at,
    created_by,
    created_at,
    updated_at
)
ON public.programme_enrollments
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    student_user_id,
    programme_id,
    curriculum_version_id,
    status,
    created_by
)
ON public.programme_enrollments
TO classroom_security_owner;

GRANT UPDATE (
    status,
    curriculum_version_id,
    updated_at
)
ON public.programme_enrollments
TO classroom_security_owner;


-- Curriculum history: controlled read access.
GRANT SELECT (
    id,
    university_id,
    programme_id,
    programme_enrollment_id,
    previous_curriculum_version_id,
    new_curriculum_version_id,
    change_type,
    change_reason,
    changed_by,
    created_at
)
ON public.programme_enrollment_curriculum_history
TO classroom_security_owner;

-- Curriculum history: insert-only access.
GRANT INSERT (
    university_id,
    programme_id,
    programme_enrollment_id,
    previous_curriculum_version_id,
    new_curriculum_version_id,
    change_type,
    change_reason,
    changed_by
)
ON public.programme_enrollment_curriculum_history
TO classroom_security_owner;

-- Audit logging.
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

-- Required schemas and identity helpers.
GRANT USAGE ON SCHEMA public
TO classroom_security_owner;

GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

GRANT EXECUTE
ON FUNCTION app_private.current_user_id()
TO classroom_security_owner;

GRANT EXECUTE
ON FUNCTION app_private.has_university_role(
    TEXT,
    UUID,
    UUID
)
TO classroom_security_owner;


SET ROLE classroom_security_owner;


-- ============================================================
-- 4. CREATE PROGRAMME ENROLMENT
-- ============================================================

CREATE OR REPLACE FUNCTION app_private.create_programme_enrollment(
    p_university_id UUID,
    p_student_user_id UUID,
    p_programme_id UUID,
    p_curriculum_version_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
    v_actor_id UUID;
    v_membership_id UUID;
    v_role_assignment_id UUID;
    v_programme_status TEXT;
    v_curriculum_programme_id UUID;
    v_enrollment_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF NOT app_private.has_university_role(
        'university_admin',
        p_university_id,
        NULL
    ) THEN
        RAISE EXCEPTION
            'University Administrator permission is required.'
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

    -- Lock and validate the programme.
    SELECT ap.status
    INTO v_programme_status
    FROM public.academic_programmes ap
    WHERE ap.id = p_programme_id
      AND ap.university_id = p_university_id
    FOR SHARE;

    IF NOT FOUND OR v_programme_status <> 'active' THEN
        RAISE EXCEPTION
            'The programme does not exist or is not active.'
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

    -- The partial unique index prevents another active or
    -- suspended programme enrolment for this student.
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
$$;


-- ============================================================
-- 5. LIST PROGRAMME ENROLMENTS
-- ============================================================

CREATE OR REPLACE FUNCTION app_private.list_programme_enrollments(
    p_university_id UUID,
    p_status TEXT DEFAULT NULL
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    student_user_id UUID,
    programme_id UUID,
    curriculum_version_id UUID,
    status VARCHAR(20),
    enrolled_at TIMESTAMPTZ,
    created_by UUID,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
BEGIN
    IF app_private.current_user_id() IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF NOT app_private.has_university_role(
        'university_admin',
        p_university_id,
        NULL
    ) THEN
        RAISE EXCEPTION
            'University Administrator permission is required.'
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
    ORDER BY pe.created_at DESC;
END;
$$;


-- ============================================================
-- 6. GET ONE PROGRAMME ENROLMENT
-- ============================================================

CREATE OR REPLACE FUNCTION app_private.get_programme_enrollment(
    p_university_id UUID,
    p_enrollment_id UUID
)
RETURNS TABLE (
    id UUID,
    university_id UUID,
    student_user_id UUID,
    programme_id UUID,
    curriculum_version_id UUID,
    status VARCHAR(20),
    enrolled_at TIMESTAMPTZ,
    created_by UUID,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
BEGIN
    IF app_private.current_user_id() IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF NOT app_private.has_university_role(
        'university_admin',
        p_university_id,
        NULL
    ) THEN
        RAISE EXCEPTION
            'University Administrator permission is required.'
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
      AND pe.id = p_enrollment_id;
END;
$$;


-- ============================================================
-- 7. UPDATE PROGRAMME ENROLMENT STATUS
-- ============================================================

CREATE OR REPLACE FUNCTION app_private.update_programme_enrollment_status(
    p_university_id UUID,
    p_enrollment_id UUID,
    p_new_status TEXT,
    p_reason TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
DECLARE
    v_actor_id UUID;
    v_current_status TEXT;
BEGIN
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF NOT app_private.has_university_role(
        'university_admin',
        p_university_id,
        NULL
    ) THEN
        RAISE EXCEPTION
            'University Administrator permission is required.'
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

    SELECT pe.status
    INTO v_current_status
    FROM public.programme_enrollments pe
    WHERE pe.id = p_enrollment_id
      AND pe.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Programme enrolment not found.'
            USING ERRCODE = 'P0002';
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
$$;


-- ============================================================
-- 8. CHANGE ENROLMENT CURRICULUM VERSION
-- ============================================================

CREATE OR REPLACE FUNCTION app_private.change_programme_enrollment_curriculum(
    p_university_id UUID,
    p_enrollment_id UUID,
    p_new_curriculum_version_id UUID,
    p_reason TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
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

    IF NOT app_private.has_university_role(
        'university_admin',
        p_university_id,
        NULL
    ) THEN
        RAISE EXCEPTION
            'University Administrator permission is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Lock the enrolment before changing its curriculum.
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

    -- Verify the new curriculum version belongs to
    -- the same programme and university.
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
            'previous_curriculum_version_id',
                v_current_curriculum_id,
            'new_curriculum_version_id',
                p_new_curriculum_version_id,
            'reason', p_reason
        )
    );

    RETURN p_enrollment_id;
END;
$$;

-- ============================================================
-- 9. GET PROGRAMME ENROLMENT CURRICULUM HISTORY
-- ============================================================

CREATE OR REPLACE FUNCTION app_private.get_programme_enrollment_curriculum_history(
    p_university_id UUID,
    p_enrollment_id UUID
)
RETURNS TABLE (
    id UUID,
    programme_id UUID,
    programme_enrollment_id UUID,
    previous_curriculum_version_id UUID,
    new_curriculum_version_id UUID,
    change_type VARCHAR(30),
    change_reason TEXT,
    changed_by UUID,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $$
BEGIN
    IF app_private.current_user_id() IS NULL THEN
        RAISE EXCEPTION 'An authenticated account is required.'
            USING ERRCODE = '42501';
    END IF;

    IF NOT app_private.has_university_role(
        'university_admin',
        p_university_id,
        NULL
    ) THEN
        RAISE EXCEPTION
            'University Administrator permission is required.'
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
    WHERE h.university_id = p_university_id
      AND h.programme_enrollment_id = p_enrollment_id
    ORDER BY h.created_at ASC, h.id ASC;
END;
$$;

-- ============================================================
-- 10. FUNCTION PERMISSIONS
-- ============================================================

REVOKE ALL ON FUNCTION
    app_private.create_programme_enrollment(
        UUID, UUID, UUID, UUID
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.list_programme_enrollments(
        UUID, TEXT
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.get_programme_enrollment(
        UUID, UUID
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.update_programme_enrollment_status(
        UUID, UUID, TEXT, TEXT
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.change_programme_enrollment_curriculum(
        UUID, UUID, UUID, TEXT
    )
FROM PUBLIC;

REVOKE ALL ON FUNCTION
    app_private.get_programme_enrollment_curriculum_history(
        UUID, UUID
    )
FROM PUBLIC;


GRANT EXECUTE ON FUNCTION
    app_private.create_programme_enrollment(
        UUID, UUID, UUID, UUID
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.list_programme_enrollments(
        UUID, TEXT
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.get_programme_enrollment(
        UUID, UUID
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.update_programme_enrollment_status(
        UUID, UUID, TEXT, TEXT
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.change_programme_enrollment_curriculum(
        UUID, UUID, UUID, TEXT
    )
TO classroom_app;

GRANT EXECUTE ON FUNCTION
    app_private.get_programme_enrollment_curriculum_history(
        UUID, UUID
    )
TO classroom_app;



-- ============================================================
-- 11. FINAL SECURITY CLEANUP
-- ============================================================

RESET ROLE;

REVOKE CREATE ON SCHEMA app_private
FROM classroom_security_owner;

COMMIT;

-- ============================================================
-- END OF MIGRATION 042
-- ============================================================
