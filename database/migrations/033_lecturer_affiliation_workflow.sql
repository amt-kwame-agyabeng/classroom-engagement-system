-- ============================================================
-- 033. LECTURER AFFILIATION WORKFLOW
-- ============================================================
-- Supports:
-- 1. Lecturer self-service affiliation requests.
-- 2. University Admin approval/rejection.
-- 3. University Admin invitations for lecturers.
-- 4. Secure lecturer role assignment.
-- ============================================================

BEGIN;

-- ------------------------------------------------------------
-- 1. General university affiliations
-- ------------------------------------------------------------

CREATE TABLE public.university_affiliations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    university_id UUID NOT NULL
        REFERENCES public.universities(id)
        ON DELETE CASCADE,

    user_id UUID NOT NULL
        REFERENCES public.users(id)
        ON DELETE CASCADE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT university_affiliations_university_user_unique
        UNIQUE (university_id, user_id)
);

COMMENT ON TABLE public.university_affiliations
IS 'General association between users and universities, independent of student membership status or role.';

-- Backfill existing university memberships.
-- This does NOT change student membership statuses.
INSERT INTO public.university_affiliations (
    university_id,
    user_id
)
SELECT
    university_id,
    user_id
FROM public.university_memberships
ON CONFLICT (university_id, user_id) DO NOTHING;


-- ------------------------------------------------------------
-- 2. Update university-scoped foreign keys to general affiliations
-- ------------------------------------------------------------

-- Role assignments: support all university roles.
ALTER TABLE public.role_assignments
    DROP CONSTRAINT role_assignments_membership_fk;

ALTER TABLE public.role_assignments
    ADD CONSTRAINT role_assignments_affiliation_fk
    FOREIGN KEY (university_id, user_id)
    REFERENCES public.university_affiliations (university_id, user_id)
    ON DELETE RESTRICT;

-- Lecturer class assignments.
ALTER TABLE public.class_section_lecturers
    DROP CONSTRAINT class_section_lecturers_membership_fk;

ALTER TABLE public.class_section_lecturers
    ADD CONSTRAINT class_section_lecturers_affiliation_fk
    FOREIGN KEY (university_id, lecturer_user_id)
    REFERENCES public.university_affiliations (university_id, user_id)
    ON DELETE RESTRICT;

-- Lecturer question responses.
ALTER TABLE public.question_responses
    DROP CONSTRAINT question_responses_lecturer_membership_fk;

ALTER TABLE public.question_responses
    ADD CONSTRAINT question_responses_lecturer_affiliation_fk
    FOREIGN KEY (university_id, lecturer_user_id)
    REFERENCES public.university_affiliations (university_id, user_id)
    ON DELETE RESTRICT;

-- University-scoped notifications.
ALTER TABLE public.notifications
    DROP CONSTRAINT notifications_university_user_fk;

ALTER TABLE public.notifications
    ADD CONSTRAINT notifications_university_affiliation_fk
    FOREIGN KEY (university_id, user_id)
    REFERENCES public.university_affiliations (university_id, user_id)
    ON DELETE RESTRICT;


-- 3. Prevent duplicate active lecturer role assignments
-- ------------------------------------------------------------

CREATE UNIQUE INDEX
    role_assignments_one_active_lecturer_per_university_idx
ON public.role_assignments (user_id, university_id)
WHERE role = 'lecturer'
  AND university_id IS NOT NULL
  AND is_active = TRUE
  AND revoked_at IS NULL;

COMMENT ON INDEX
    public.role_assignments_one_active_lecturer_per_university_idx
IS 'Prevents duplicate active lecturer role assignments per user and university.';


-- ------------------------------------------------------------
-- 4. Lecturer affiliation requests
-- ------------------------------------------------------------

CREATE TABLE public.lecturer_affiliation_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    university_id UUID NOT NULL
        REFERENCES public.universities(id)
        ON DELETE CASCADE,

    user_id UUID NOT NULL
        REFERENCES public.users(id)
        ON DELETE CASCADE,

    staff_id VARCHAR(100) NOT NULL,

    department_id UUID NULL,

    status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'approved', 'rejected')),

    reviewed_by UUID NULL
        REFERENCES public.users(id)
        ON DELETE RESTRICT,

    reviewed_at TIMESTAMPTZ NULL,

    rejection_reason TEXT NULL,

    created_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    updated_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    CONSTRAINT lecturer_affiliation_staff_id_not_empty
        CHECK (length(trim(staff_id)) > 0),

    CONSTRAINT lecturer_affiliation_rejection_reason_check
        CHECK (
            status <> 'rejected'
            OR length(trim(rejection_reason)) > 0
        ),

    CONSTRAINT lecturer_affiliation_review_state_check
        CHECK (
            (
                status = 'pending'
                AND reviewed_by IS NULL
                AND reviewed_at IS NULL
            )
            OR
            (
                status IN ('approved', 'rejected')
                AND reviewed_by IS NOT NULL
                AND reviewed_at IS NOT NULL
            )
        ),

    CONSTRAINT lecturer_affiliation_department_university_fk
        FOREIGN KEY (department_id, university_id)
        REFERENCES public.departments (id, university_id)
        ON DELETE SET NULL (department_id)
);


-- ------------------------------------------------------------
-- 5. Indexes for affiliation requests
-- ------------------------------------------------------------

CREATE INDEX lecturer_affiliation_requests_university_status_idx
    ON public.lecturer_affiliation_requests (
        university_id,
        status,
        created_at
    );

CREATE INDEX lecturer_affiliation_requests_user_idx
    ON public.lecturer_affiliation_requests (user_id);

CREATE INDEX lecturer_affiliation_requests_department_idx
    ON public.lecturer_affiliation_requests (department_id)
    WHERE department_id IS NOT NULL;


-- Prevent multiple pending affiliation requests per user
-- at the same university.

CREATE UNIQUE INDEX
    lecturer_affiliation_one_pending_request_per_user_idx
ON public.lecturer_affiliation_requests (
    university_id,
    user_id
)
WHERE status = 'pending';


-- ------------------------------------------------------------
-- 6. Lecturer invitations
-- ------------------------------------------------------------

CREATE TABLE public.lecturer_invitations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    university_id UUID NOT NULL
        REFERENCES public.universities(id)
        ON DELETE CASCADE,

    email VARCHAR(255) NOT NULL,

    staff_id VARCHAR(100) NOT NULL,

    department_id UUID NULL,

    invitation_token_hash VARCHAR(64) NOT NULL UNIQUE,

    status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (
            status IN (
                'pending',
                'accepted',
                'revoked',
                'expired'
            )
        ),

    invited_by UUID NOT NULL
        REFERENCES public.users(id),

    accepted_by UUID NULL
        REFERENCES public.users(id)
        ON DELETE RESTRICT,

    expires_at TIMESTAMPTZ NOT NULL,

    accepted_at TIMESTAMPTZ NULL,

    created_at TIMESTAMPTZ NOT NULL
        DEFAULT clock_timestamp(),

    CONSTRAINT lecturer_invitation_email_normalized
        CHECK (
            email = lower(trim(email))
            AND email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
        ),

    CONSTRAINT lecturer_invitation_staff_id_not_empty
        CHECK (length(trim(staff_id)) > 0),

    CONSTRAINT lecturer_invitation_token_hash_format
        CHECK (
            invitation_token_hash ~ '^[a-f0-9]{64}$'
        ),

    CONSTRAINT lecturer_invitation_department_university_fk
        FOREIGN KEY (department_id, university_id)
        REFERENCES public.departments (id, university_id)
        ON DELETE SET NULL (department_id),

    CONSTRAINT lecturer_invitation_acceptance_state_check
        CHECK (
            (
                status = 'accepted'
                AND accepted_by IS NOT NULL
                AND accepted_at IS NOT NULL
            )
            OR
            (
                status <> 'accepted'
                AND accepted_at IS NULL
                AND accepted_by IS NULL
            )
        )
);


-- ------------------------------------------------------------
-- 7. Invitation indexes
-- ------------------------------------------------------------

CREATE INDEX lecturer_invitations_university_status_idx
    ON public.lecturer_invitations (
        university_id,
        status,
        created_at
    );

CREATE INDEX lecturer_invitations_email_idx
    ON public.lecturer_invitations (
        lower(email)
    );

CREATE INDEX lecturer_invitations_invited_by_idx
    ON public.lecturer_invitations (
        invited_by
    );

CREATE INDEX lecturer_invitations_expiry_idx
    ON public.lecturer_invitations (
        expires_at
    )
    WHERE status = 'pending';


-- Prevent multiple pending invitations for the same
-- email address within the same university.

CREATE UNIQUE INDEX
    lecturer_invitations_one_pending_per_email_idx
ON public.lecturer_invitations (
    university_id,
    lower(email)
)
WHERE status = 'pending';


-- ------------------------------------------------------------
-- 8. Lecturer affiliation request permissions
-- ------------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    user_id,
    staff_id,
    department_id,
    status,
    reviewed_by,
    reviewed_at,
    rejection_reason,
    created_at,
    updated_at
)
ON public.lecturer_affiliation_requests
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    user_id,
    staff_id,
    department_id,
    status,
    created_at,
    updated_at
)
ON public.lecturer_affiliation_requests
TO classroom_security_owner;

GRANT UPDATE (
    status,
    reviewed_by,
    reviewed_at,
    rejection_reason,
    updated_at
)
ON public.lecturer_affiliation_requests
TO classroom_security_owner;


-- ------------------------------------------------------------
-- 9. Lecturer invitation permissions
-- ------------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    email,
    staff_id,
    department_id,
    invitation_token_hash,
    status,
    invited_by,
    accepted_by,
    expires_at,
    accepted_at,
    created_at
)
ON public.lecturer_invitations
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    email,
    staff_id,
    department_id,
    invitation_token_hash,
    status,
    invited_by,
    expires_at,
    created_at
)
ON public.lecturer_invitations
TO classroom_security_owner;

GRANT UPDATE (
    status,
    accepted_by,
    accepted_at
)
ON public.lecturer_invitations
TO classroom_security_owner;

-- ------------------------------------------------------------
-- 10. University affiliation permissions
-- ------------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    user_id,
    created_at,
    updated_at
)
ON public.university_affiliations
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    user_id,
    created_at,
    updated_at
)
ON public.university_affiliations
TO classroom_security_owner;


-- ------------------------------------------------------------
-- 10. Role assignment permissions
-- ------------------------------------------------------------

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

GRANT INSERT (
    user_id,
    university_id,
    department_id,
    role,
    assigned_by,
    is_active,
    revoked_at
)
ON public.role_assignments
TO classroom_security_owner;


-- ------------------------------------------------------------
-- 11. University permissions
-- ------------------------------------------------------------

GRANT SELECT (
    id,
    name,
    status
)
ON public.universities
TO classroom_security_owner;


-- ------------------------------------------------------------
-- 12. Department permissions
-- ------------------------------------------------------------

GRANT SELECT (
    id,
    university_id,
    is_active
)
ON public.departments
TO classroom_security_owner;


-- ------------------------------------------------------------
-- 13. User permissions
-- ------------------------------------------------------------

GRANT SELECT (
    id,
    full_name,
    email,
    account_status,
    email_verified_at
)
ON public.users
TO classroom_security_owner;


-- ------------------------------------------------------------
-- 14. Audit log permissions
-- ------------------------------------------------------------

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


-- ------------------------------------------------------------
-- 15. Allow controlled function creation
-- ------------------------------------------------------------

GRANT CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;


-- ------------------------------------------------------------
-- 15A. Support general university affiliations in identity
--      and role authorization.
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.current_university_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
    SELECT verified.verified_university_id
    FROM app_private.verify_identity_token(
        pg_catalog.current_setting('app.identity_token', true)
    ) AS verified
    JOIN public.users AS u
      ON u.id = verified.verified_user_id
    JOIN public.universities AS university
      ON university.id = verified.verified_university_id
    WHERE u.account_status = 'active'
      AND u.email_verified_at IS NOT NULL
      AND university.status = 'active'
     AND (
    EXISTS (
        SELECT 1
        FROM public.university_affiliations AS affiliation
        JOIN public.role_assignments AS assignment
          ON assignment.user_id = affiliation.user_id
         AND assignment.university_id = affiliation.university_id
        WHERE affiliation.user_id = verified.verified_user_id
          AND affiliation.university_id = verified.verified_university_id
          AND assignment.role IN (
              'university_admin',
              'department_admin',
              'lecturer'
          )
          AND assignment.is_active = true
          AND assignment.revoked_at IS NULL
    )
    OR EXISTS (
        SELECT 1
        FROM public.university_memberships AS membership
        WHERE membership.user_id = verified.verified_user_id
          AND membership.university_id = verified.verified_university_id
          AND membership.membership_status = 'active'
          AND membership.deactivated_at IS NULL
    )
    OR EXISTS (
        SELECT 1
        FROM public.role_assignments AS assignment
        WHERE assignment.user_id = verified.verified_user_id
          AND assignment.role = 'platform_admin'
          AND assignment.university_id IS NULL
          AND assignment.department_id IS NULL
          AND assignment.is_active = true
          AND assignment.revoked_at IS NULL
    )
)
    LIMIT 1;
$function$;

ALTER FUNCTION app_private.current_university_id()
    OWNER TO classroom_security_owner;


CREATE OR REPLACE FUNCTION app_private.has_university_role(
    p_role text,
    p_university_id uuid,
    p_department_id uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
    SELECT EXISTS (
        SELECT 1
        FROM public.role_assignments AS ra
        WHERE ra.user_id = app_private.current_user_id()
          AND ra.university_id = p_university_id
          AND p_university_id = app_private.current_university_id()
          AND ra.role = p_role
          AND ra.is_active = true
          AND ra.revoked_at IS NULL
          AND p_role IN (
              'university_admin',
              'department_admin',
              'lecturer',
              'student'
          )
          AND (
              (
                  p_role = 'department_admin'
                  AND p_department_id IS NOT NULL
                  AND ra.department_id = p_department_id
              )
              OR
              (
                  p_role = 'lecturer'
                  AND p_department_id IS NULL
              )
              OR
              (
                  p_role IN ('university_admin', 'student')
                  AND p_department_id IS NULL
                  AND ra.department_id IS NULL
              )
          )
          AND (
              (
                  p_role = 'student'
                  AND EXISTS (
                      SELECT 1
                      FROM public.university_memberships AS membership
                      WHERE membership.user_id = ra.user_id
                        AND membership.university_id = ra.university_id
                        AND membership.membership_status = 'active'
                        AND membership.deactivated_at IS NULL
                  )
              )
              OR
              (
                  p_role <> 'student'
                  AND EXISTS (
                      SELECT 1
                      FROM public.university_affiliations AS affiliation
                      WHERE affiliation.user_id = ra.user_id
                        AND affiliation.university_id = ra.university_id
                  )
              )
          )
    );
$function$;

ALTER FUNCTION app_private.has_university_role(text, uuid, uuid)
    OWNER TO classroom_security_owner;

REVOKE ALL ON FUNCTION app_private.current_university_id()
    FROM PUBLIC;

GRANT EXECUTE ON FUNCTION app_private.current_university_id()
    TO classroom_app;

REVOKE ALL ON FUNCTION app_private.has_university_role(text, uuid, uuid)
    FROM PUBLIC;

GRANT EXECUTE ON FUNCTION app_private.has_university_role(text, uuid, uuid)
    TO classroom_app;


-- ------------------------------------------------------------
-- 16. Submit lecturer affiliation request
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.submit_lecturer_affiliation_request(
    p_university_id UUID,
    p_staff_id VARCHAR(100),
    p_department_id UUID DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $$
DECLARE
    v_actor_id UUID;
    v_verified_user_id UUID;
    v_verified_university_id UUID;
    v_university_status TEXT;
    v_department_active BOOLEAN;
    v_existing_lecturer_role BOOLEAN;
    v_affiliation_request_id UUID;
    v_staff_id VARCHAR(100);
BEGIN

    -- --------------------------------------------------------
    -- 1. Verify the authenticated user.
    -- --------------------------------------------------------

    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An active, verified account is required.'
            USING ERRCODE = '42501';
    END IF;


    -- --------------------------------------------------------
    -- 2. Verify the signed university context.
    -- --------------------------------------------------------

    SELECT
        verified.verified_user_id,
        verified.verified_university_id
    INTO
        v_verified_user_id,
        v_verified_university_id
    FROM app_private.verify_identity_token(
        pg_catalog.current_setting('app.identity_token', true)
    ) AS verified;

    IF v_verified_user_id IS NULL
       OR v_verified_user_id <> v_actor_id
       OR v_verified_university_id IS NULL
       OR v_verified_university_id <> p_university_id
    THEN
        RAISE EXCEPTION 'The authenticated university context is invalid.'
            USING ERRCODE = '42501';
    END IF;


    -- --------------------------------------------------------
    -- 3. Validate required parameters.
    -- --------------------------------------------------------

    IF p_university_id IS NULL THEN
        RAISE EXCEPTION 'A university ID is required.'
            USING ERRCODE = '22023';
    END IF;

    v_staff_id := NULLIF(trim(p_staff_id), '');

    IF v_staff_id IS NULL THEN
        RAISE EXCEPTION 'A staff ID is required.'
            USING ERRCODE = '22023';
    END IF;

    IF length(v_staff_id) > 100 THEN
        RAISE EXCEPTION 'Staff ID cannot exceed 100 characters.'
            USING ERRCODE = '22023';
    END IF;


    -- --------------------------------------------------------
    -- 4. Verify the university is active.
    -- --------------------------------------------------------

    SELECT u.status::TEXT
    INTO v_university_status
    FROM public.universities AS u
    WHERE u.id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'University not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_university_status <> 'active' THEN
        RAISE EXCEPTION 'Affiliation requests are only available for active universities.'
            USING ERRCODE = '23514';
    END IF;


    -- --------------------------------------------------------
    -- 5. Validate the optional department.
    -- --------------------------------------------------------

    IF p_department_id IS NOT NULL THEN

        SELECT d.is_active
        INTO v_department_active
        FROM public.departments AS d
        WHERE d.id = p_department_id
          AND d.university_id = p_university_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'The department does not belong to this university.'
                USING ERRCODE = '23503';
        END IF;

        IF v_department_active IS NOT TRUE THEN
            RAISE EXCEPTION 'The selected department is inactive.'
                USING ERRCODE = '23514';
        END IF;

    END IF;


    -- --------------------------------------------------------
    -- 6. Prevent duplicate active lecturer assignments.
    -- --------------------------------------------------------

    SELECT EXISTS (
        SELECT 1
        FROM public.role_assignments AS ra
        WHERE ra.user_id = v_actor_id
          AND ra.university_id = p_university_id
          AND ra.role = 'lecturer'
          AND ra.is_active = TRUE
          AND ra.revoked_at IS NULL
    )
    INTO v_existing_lecturer_role;

    IF v_existing_lecturer_role THEN
        RAISE EXCEPTION 'You already have an active lecturer affiliation at this university.'
            USING ERRCODE = '23505';
    END IF;


    -- --------------------------------------------------------
    -- 7. Create the affiliation request.
    -- --------------------------------------------------------

    INSERT INTO public.lecturer_affiliation_requests (
        university_id,
        user_id,
        staff_id,
        department_id,
        status,
        created_at,
        updated_at
    )
    VALUES (
        p_university_id,
        v_actor_id,
        v_staff_id,
        p_department_id,
        'pending',
        clock_timestamp(),
        clock_timestamp()
    )
    RETURNING id INTO v_affiliation_request_id;


    -- --------------------------------------------------------
    -- 8. Record the audit event.
    -- --------------------------------------------------------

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
        'administration',
        'lecturer_affiliation_request_submitted',
        'lecturer_affiliation_request',
        v_affiliation_request_id,
        pg_catalog.jsonb_build_object(
            'staff_id', v_staff_id,
            'department_id', p_department_id,
            'status', 'pending'
        )
    );


    -- --------------------------------------------------------
    -- 9. Return the request ID.
    -- --------------------------------------------------------

    RETURN v_affiliation_request_id;

END;
$$;

-- ------------------------------------------------------------
-- 17. Secure lecturer affiliation submission function
-- ------------------------------------------------------------

ALTER FUNCTION app_private.submit_lecturer_affiliation_request(
    UUID,
    VARCHAR,
    UUID
)
OWNER TO classroom_security_owner;

REVOKE ALL ON FUNCTION
    app_private.submit_lecturer_affiliation_request(
        UUID,
        VARCHAR,
        UUID
    )
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION
    app_private.submit_lecturer_affiliation_request(
        UUID,
        VARCHAR,
        UUID
    )
TO classroom_app;




-- ------------------------------------------------------------
-- 18. Approve lecturer affiliation request
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.approve_lecturer_affiliation_request(
    p_university_id UUID,
    p_request_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $$
DECLARE
    v_actor_id UUID;
    v_verified_user_id UUID;
    v_verified_university_id UUID;
    v_university_status TEXT;

    v_lecturer_user_id UUID;
    v_request_status TEXT;
    v_staff_id VARCHAR(100);
    v_department_id UUID;

    v_account_status TEXT;
    v_email_verified_at TIMESTAMPTZ;
    v_department_active BOOLEAN;
    v_existing_lecturer_role BOOLEAN;
    v_approved_at TIMESTAMPTZ;
BEGIN

    -- --------------------------------------------------------
    -- 1. Verify the authenticated administrator.
    -- --------------------------------------------------------

    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An active, verified account is required.'
            USING ERRCODE = '42501';
    END IF;


    -- --------------------------------------------------------
    -- 2. Verify the signed university context.
    -- --------------------------------------------------------

    SELECT
        verified.verified_user_id,
        verified.verified_university_id
    INTO
        v_verified_user_id,
        v_verified_university_id
    FROM app_private.verify_identity_token(
        pg_catalog.current_setting('app.identity_token', true)
    ) AS verified;

    IF v_verified_user_id IS NULL
       OR v_verified_user_id <> v_actor_id
       OR v_verified_university_id IS NULL
       OR v_verified_university_id <> p_university_id
    THEN
        RAISE EXCEPTION 'The authenticated university context is invalid.'
            USING ERRCODE = '42501';
    END IF;


    -- --------------------------------------------------------
    -- 3. Validate required parameters.
    -- --------------------------------------------------------

    IF p_university_id IS NULL OR p_request_id IS NULL THEN
        RAISE EXCEPTION 'University ID and request ID are required.'
            USING ERRCODE = '22023';
    END IF;


    -- --------------------------------------------------------
    -- 4. Verify the university is active.
    -- --------------------------------------------------------

    SELECT u.status::TEXT
    INTO v_university_status
    FROM public.universities AS u
    WHERE u.id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'University not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_university_status <> 'active' THEN
        RAISE EXCEPTION 'University is not active.'
            USING ERRCODE = '23514';
    END IF;


    -- --------------------------------------------------------
    -- 5. Verify University Admin authorization.
    -- --------------------------------------------------------

    IF NOT app_private.has_university_role(
        'university_admin',
        p_university_id,
        NULL
    ) THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;


    -- --------------------------------------------------------
    -- 6. Lock the lecturer affiliation request.
    -- --------------------------------------------------------

    SELECT
        r.user_id,
        r.status,
        r.staff_id,
        r.department_id
    INTO
        v_lecturer_user_id,
        v_request_status,
        v_staff_id,
        v_department_id
    FROM public.lecturer_affiliation_requests AS r
    WHERE r.id = p_request_id
      AND r.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Lecturer affiliation request not found.'
            USING ERRCODE = 'P0002';
    END IF;


    -- --------------------------------------------------------
    -- 7. Ensure the request is still pending.
    -- --------------------------------------------------------

    IF v_request_status <> 'pending' THEN
        RAISE EXCEPTION 'Only pending lecturer affiliation requests can be approved.'
            USING ERRCODE = '23514';
    END IF;


    -- --------------------------------------------------------
    -- 8. Verify the lecturer account.
    -- --------------------------------------------------------

    SELECT
        u.account_status,
        u.email_verified_at
    INTO
        v_account_status,
        v_email_verified_at
    FROM public.users AS u
    WHERE u.id = v_lecturer_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Lecturer account not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_account_status <> 'active' THEN
        RAISE EXCEPTION 'The lecturer account is not active.'
            USING ERRCODE = '23514';
    END IF;

    IF v_email_verified_at IS NULL THEN
        RAISE EXCEPTION 'The lecturer email address has not been verified.'
            USING ERRCODE = '23514';
    END IF;


    -- --------------------------------------------------------
    -- 9. Validate the department.
    -- --------------------------------------------------------

    IF v_department_id IS NOT NULL THEN

        SELECT d.is_active
        INTO v_department_active
        FROM public.departments AS d
        WHERE d.id = v_department_id
          AND d.university_id = p_university_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'The requested department does not belong to this university.'
                USING ERRCODE = '23503';
        END IF;

        IF v_department_active IS NOT TRUE THEN
            RAISE EXCEPTION 'The requested department is inactive.'
                USING ERRCODE = '23514';
        END IF;

    END IF;


    -- --------------------------------------------------------
    -- 10. Prevent duplicate active lecturer roles.
    -- --------------------------------------------------------

    SELECT EXISTS (
        SELECT 1
        FROM public.role_assignments AS ra
        WHERE ra.user_id = v_lecturer_user_id
          AND ra.university_id = p_university_id
          AND ra.role = 'lecturer'
          AND ra.is_active = TRUE
          AND ra.revoked_at IS NULL
    )
    INTO v_existing_lecturer_role;

    IF v_existing_lecturer_role THEN
        RAISE EXCEPTION 'The lecturer already has an active lecturer role at this university.'
            USING ERRCODE = '23505';
    END IF;


    -- --------------------------------------------------------
    -- 11. Create the general university affiliation.
    -- --------------------------------------------------------

    INSERT INTO public.university_affiliations (
        university_id,
        user_id,
        created_at,
        updated_at
    )
    VALUES (
        p_university_id,
        v_lecturer_user_id,
        pg_catalog.clock_timestamp(),
        pg_catalog.clock_timestamp()
    )
    ON CONFLICT (university_id, user_id)
    DO NOTHING;


    -- --------------------------------------------------------
    -- 12. Assign the lecturer role.
    -- --------------------------------------------------------

    INSERT INTO public.role_assignments (
        user_id,
        university_id,
        department_id,
        role,
        assigned_by,
        is_active,
        revoked_at
    )
    VALUES (
        v_lecturer_user_id,
        p_university_id,
        NULL,
        'lecturer',
        v_actor_id,
        TRUE,
        NULL
    );


    -- --------------------------------------------------------
    -- 13. Approve the affiliation request.
    -- --------------------------------------------------------

    v_approved_at := pg_catalog.clock_timestamp();

    UPDATE public.lecturer_affiliation_requests
    SET
        status = 'approved',
        reviewed_by = v_actor_id,
        reviewed_at = v_approved_at,
        rejection_reason = NULL,
        updated_at = v_approved_at
    WHERE id = p_request_id
      AND university_id = p_university_id;


    -- --------------------------------------------------------
    -- 14. Record the audit event.
    -- --------------------------------------------------------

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
        'administration',
        'lecturer_affiliation_request_approved',
        'lecturer_affiliation_request',
        p_request_id,
        pg_catalog.jsonb_build_object(
            'lecturer_user_id', v_lecturer_user_id,
            'staff_id', v_staff_id,
            'department_id', v_department_id,
            'role', 'lecturer',
            'approved_at', v_approved_at
        )
    );


    -- --------------------------------------------------------
    -- 15. Return the approved request ID.
    -- --------------------------------------------------------

    RETURN p_request_id;

END;
$$;


ALTER FUNCTION app_private.approve_lecturer_affiliation_request(
    UUID,
    UUID
)
OWNER TO classroom_security_owner;

REVOKE ALL ON FUNCTION
    app_private.approve_lecturer_affiliation_request(
        UUID,
        UUID
    )
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION
    app_private.approve_lecturer_affiliation_request(
        UUID,
        UUID
    )
TO classroom_app;

-- ------------------------------------------------------------
-- 19. Reject lecturer affiliation request
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.reject_lecturer_affiliation_request(
    p_university_id UUID,
    p_request_id UUID,
    p_rejection_reason TEXT
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $$
DECLARE
    v_actor_id UUID;
    v_verified_user_id UUID;
    v_verified_university_id UUID;
    v_university_status TEXT;

    v_lecturer_user_id UUID;
    v_request_status TEXT;
    v_rejection_reason TEXT;
    v_rejected_at TIMESTAMPTZ;
BEGIN

    -- --------------------------------------------------------
    -- 1. Verify the authenticated administrator.
    -- --------------------------------------------------------

    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An active, verified account is required.'
            USING ERRCODE = '42501';
    END IF;


    -- --------------------------------------------------------
    -- 2. Verify the signed university context.
    -- --------------------------------------------------------

    SELECT
        verified.verified_user_id,
        verified.verified_university_id
    INTO
        v_verified_user_id,
        v_verified_university_id
    FROM app_private.verify_identity_token(
        pg_catalog.current_setting('app.identity_token', true)
    ) AS verified;

    IF v_verified_user_id IS NULL
       OR v_verified_user_id <> v_actor_id
       OR v_verified_university_id IS NULL
       OR v_verified_university_id <> p_university_id
    THEN
        RAISE EXCEPTION 'The authenticated university context is invalid.'
            USING ERRCODE = '42501';
    END IF;


    -- --------------------------------------------------------
    -- 3. Validate supplied IDs.
    -- --------------------------------------------------------

    IF p_university_id IS NULL OR p_request_id IS NULL THEN
        RAISE EXCEPTION 'University ID and request ID are required.'
            USING ERRCODE = '22023';
    END IF;


    -- --------------------------------------------------------
    -- 4. Validate the rejection reason.
    -- --------------------------------------------------------

    v_rejection_reason := pg_catalog.btrim(p_rejection_reason);

    IF v_rejection_reason IS NULL
       OR pg_catalog.length(v_rejection_reason) < 5
       OR pg_catalog.length(v_rejection_reason) > 5000
    THEN
        RAISE EXCEPTION
            'Rejection reason must contain between 5 and 5000 characters.'
            USING ERRCODE = '22023';
    END IF;


    -- --------------------------------------------------------
    -- 5. Verify the university is active.
    -- --------------------------------------------------------

    SELECT u.status::TEXT
    INTO v_university_status
    FROM public.universities AS u
    WHERE u.id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'University not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_university_status <> 'active' THEN
        RAISE EXCEPTION 'University is not active.'
            USING ERRCODE = '23514';
    END IF;


    -- --------------------------------------------------------
    -- 6. Verify University Admin authorization.
    -- --------------------------------------------------------

    IF NOT app_private.has_university_role(
        'university_admin',
        p_university_id,
        NULL
    ) THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;


    -- --------------------------------------------------------
    -- 7. Lock the lecturer affiliation request.
    -- --------------------------------------------------------

    SELECT
        r.user_id,
        r.status
    INTO
        v_lecturer_user_id,
        v_request_status
    FROM public.lecturer_affiliation_requests AS r
    WHERE r.id = p_request_id
      AND r.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Lecturer affiliation request not found.'
            USING ERRCODE = 'P0002';
    END IF;


    -- --------------------------------------------------------
    -- 8. Ensure the request is still pending.
    -- --------------------------------------------------------

    IF v_request_status <> 'pending' THEN
        RAISE EXCEPTION 'Only pending lecturer affiliation requests can be rejected.'
            USING ERRCODE = '23514';
    END IF;


    -- --------------------------------------------------------
    -- 9. Reject the affiliation request.
    -- --------------------------------------------------------

    v_rejected_at := pg_catalog.clock_timestamp();

    UPDATE public.lecturer_affiliation_requests
    SET
        status = 'rejected',
        reviewed_by = v_actor_id,
        reviewed_at = v_rejected_at,
        rejection_reason = v_rejection_reason,
        updated_at = v_rejected_at
    WHERE id = p_request_id
      AND university_id = p_university_id;


    -- --------------------------------------------------------
    -- 10. Record the audit event.
    -- --------------------------------------------------------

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
        'administration',
        'lecturer_affiliation_request_rejected',
        'lecturer_affiliation_request',
        p_request_id,
        pg_catalog.jsonb_build_object(
            'lecturer_user_id', v_lecturer_user_id,
            'status', 'rejected',
            'rejection_reason', v_rejection_reason,
            'rejected_at', v_rejected_at
        )
    );


    -- --------------------------------------------------------
    -- 11. Return the rejected request ID.
    -- --------------------------------------------------------

    RETURN p_request_id;

END;
$$;


ALTER FUNCTION app_private.reject_lecturer_affiliation_request(
    UUID,
    UUID,
    TEXT
)
OWNER TO classroom_security_owner;

REVOKE ALL ON FUNCTION
    app_private.reject_lecturer_affiliation_request(
        UUID,
        UUID,
        TEXT
    )
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION
    app_private.reject_lecturer_affiliation_request(
        UUID,
        UUID,
        TEXT
    )
TO classroom_app;

-- ------------------------------------------------------------
-- 17. Replace university application approval workflow
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.approve_university_application(
    p_request_id UUID,
    p_review_notes TEXT DEFAULT NULL
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $$
DECLARE
    v_actor_id UUID;
    v_request RECORD;
    v_admin_user_id UUID;
    v_university_id UUID;
BEGIN
    -- Authorize the reviewing Platform Administrator.
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL
       OR NOT app_private.is_platform_admin()
    THEN
        RAISE EXCEPTION 'Platform Administrator privileges are required.'
            USING ERRCODE = '42501';
    END IF;

    IF p_request_id IS NULL THEN
        RAISE EXCEPTION 'An application ID is required.'
            USING ERRCODE = '22023';
    END IF;

    IF p_review_notes IS NOT NULL
       AND length(trim(p_review_notes)) > 5000
    THEN
        RAISE EXCEPTION 'Review notes cannot exceed 5000 characters.'
            USING ERRCODE = '22023';
    END IF;

    -- Lock the application against concurrent approval.
    SELECT
        ur.id,
        ur.university_id,
        ur.institution_name,
        ur.website,
        ur.country,
        ur.proposed_admin_email,
        ur.status,
        ur.review_notes
    INTO v_request
    FROM public.university_requests AS ur
    WHERE ur.id = p_request_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'University application not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_request.status NOT IN ('pending', 'under_review') THEN
        RAISE EXCEPTION
            'Only pending or under-review applications can be approved.'
            USING ERRCODE = '23514';
    END IF;

    IF v_request.university_id IS NOT NULL THEN
        RAISE EXCEPTION
            'This application is already linked to a university.'
            USING ERRCODE = '23514';
    END IF;

    -- Verify and lock the proposed administrator's account.
    SELECT u.id
    INTO v_admin_user_id
    FROM public.users AS u
    WHERE lower(trim(u.email)) =
          lower(trim(v_request.proposed_admin_email))
      AND u.account_status = 'active'
      AND u.email_verified_at IS NOT NULL
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'The proposed administrator must have an active account with a verified matching email address.'
            USING ERRCODE = '23514';
    END IF;

    -- Create the active university.
    INSERT INTO public.universities (
        name,
        website,
        country,
        status,
        approved_at
    )
    VALUES (
        v_request.institution_name,
        v_request.website,
        v_request.country,
        'active',
        pg_catalog.clock_timestamp()
    )
    RETURNING id INTO v_university_id;

    -- Create a general university affiliation.
    -- Do not create a student membership for an administrator.
    INSERT INTO public.university_affiliations (
        university_id,
        user_id,
        created_at,
        updated_at
    )
    VALUES (
        v_university_id,
        v_admin_user_id,
        pg_catalog.clock_timestamp(),
        pg_catalog.clock_timestamp()
    );

    -- Assign the University Administrator role.
    INSERT INTO public.role_assignments (
        id,
        user_id,
        university_id,
        department_id,
        role,
        assigned_by
    )
    VALUES (
        gen_random_uuid(),
        v_admin_user_id,
        v_university_id,
        NULL,
        'university_admin',
        v_actor_id
    );

    -- Mark the application as approved.
    UPDATE public.university_requests
    SET
        university_id = v_university_id,
        status = 'approved',
        reviewed_by = v_actor_id,
        reviewed_at = pg_catalog.clock_timestamp(),
        review_notes = COALESCE(
            NULLIF(trim(p_review_notes), ''),
            v_request.review_notes
        ),
        updated_at = pg_catalog.clock_timestamp()
    WHERE id = p_request_id;

    -- Record the completed onboarding operation.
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
        v_university_id,
        v_actor_id,
        'administration',
        'university_application_approved',
        'university_request',
        p_request_id,
        pg_catalog.jsonb_build_object(
            'institution_name', v_request.institution_name,
            'university_id', v_university_id,
            'administrator_user_id', v_admin_user_id
        )
    );

    RETURN v_university_id;
END;
$$;

ALTER FUNCTION app_private.approve_university_application(
    UUID,
    TEXT
)
OWNER TO classroom_security_owner;

REVOKE ALL ON FUNCTION
    app_private.approve_university_application(UUID, TEXT)
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION
    app_private.approve_university_application(UUID, TEXT)
TO classroom_app;

-- ------------------------------------------------------------
-- Replace student membership approval for general affiliations
-- ------------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.approve_student_membership_request(
    p_university_id UUID,
    p_membership_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $$
DECLARE
    v_actor_id UUID;
    v_verified_user_id UUID;
    v_verified_university_id UUID;
    v_university_status TEXT;
    v_membership_user_id UUID;
    v_membership_status TEXT;
    v_membership_deactivated_at TIMESTAMPTZ;
    v_student_account_status TEXT;
    v_student_email_verified_at TIMESTAMPTZ;
    v_existing_student_role BOOLEAN;
    v_approved_at TIMESTAMPTZ;
BEGIN
    -- 1. Verify the authenticated administrator.
    v_actor_id := app_private.current_user_id();

    IF v_actor_id IS NULL THEN
        RAISE EXCEPTION 'An active, verified account is required.'
            USING ERRCODE = '42501';
    END IF;

    -- 2. Verify the signed university context.
    SELECT
        verified.verified_user_id,
        verified.verified_university_id
    INTO
        v_verified_user_id,
        v_verified_university_id
    FROM app_private.verify_identity_token(
        pg_catalog.current_setting('app.identity_token', true)
    ) AS verified;

    IF v_verified_user_id IS NULL
       OR v_verified_user_id <> v_actor_id
       OR v_verified_university_id IS NULL
       OR v_verified_university_id <> p_university_id
    THEN
        RAISE EXCEPTION 'The authenticated university context is invalid.'
            USING ERRCODE = '42501';
    END IF;

    -- 3. Validate supplied IDs.
    IF p_university_id IS NULL OR p_membership_id IS NULL THEN
        RAISE EXCEPTION 'University ID and membership ID are required.'
            USING ERRCODE = '22023';
    END IF;

    -- 4. Verify university is active.
    SELECT u.status::TEXT
    INTO v_university_status
    FROM public.universities AS u
    WHERE u.id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'University not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_university_status <> 'active' THEN
        RAISE EXCEPTION 'University is not active.'
            USING ERRCODE = '23514';
    END IF;

    -- 5. Verify University Admin authorization.
    IF NOT app_private.has_university_role(
        'university_admin',
        p_university_id,
        NULL
    ) THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    -- 6. Lock membership request.
    SELECT
        m.user_id,
        m.membership_status,
        m.deactivated_at
    INTO
        v_membership_user_id,
        v_membership_status,
        v_membership_deactivated_at
    FROM public.university_memberships AS m
    WHERE m.id = p_membership_id
      AND m.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Membership request not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- 7. Ensure request is pending.
    IF v_membership_status <> 'pending'
       OR v_membership_deactivated_at IS NOT NULL
    THEN
        RAISE EXCEPTION 'Only pending membership requests can be approved.'
            USING ERRCODE = '23514';
    END IF;

    -- 8. Verify student account.
    SELECT
        u.account_status,
        u.email_verified_at
    INTO
        v_student_account_status,
        v_student_email_verified_at
    FROM public.users AS u
    WHERE u.id = v_membership_user_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Student account not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_student_account_status <> 'active' THEN
        RAISE EXCEPTION 'The student account is not active.'
            USING ERRCODE = '23514';
    END IF;

    IF v_student_email_verified_at IS NULL THEN
        RAISE EXCEPTION 'The student email address has not been verified.'
            USING ERRCODE = '23514';
    END IF;

    -- 9. Prevent duplicate active student roles.
    SELECT EXISTS (
        SELECT 1
        FROM public.role_assignments AS ra
        WHERE ra.user_id = v_membership_user_id
          AND ra.university_id = p_university_id
          AND ra.role = 'student'
          AND ra.is_active = TRUE
          AND ra.revoked_at IS NULL
    )
    INTO v_existing_student_role;

    IF v_existing_student_role THEN
        RAISE EXCEPTION 'The student already has an active student role.'
            USING ERRCODE = '23505';
    END IF;

    -- 10. Activate student-specific membership.
    v_approved_at := pg_catalog.clock_timestamp();

    UPDATE public.university_memberships
    SET
        membership_status = 'active',
        joined_at = v_approved_at,
        deactivated_at = NULL,
        updated_at = v_approved_at
    WHERE id = p_membership_id
      AND university_id = p_university_id;

    -- 11. Ensure general university affiliation exists.
    INSERT INTO public.university_affiliations (
        university_id,
        user_id,
        created_at,
        updated_at
    )
    VALUES (
        p_university_id,
        v_membership_user_id,
        v_approved_at,
        v_approved_at
    )
    ON CONFLICT (university_id, user_id) DO NOTHING;

    -- 12. Assign student role.
    INSERT INTO public.role_assignments (
        user_id,
        university_id,
        department_id,
        role,
        assigned_by,
        is_active,
        revoked_at
    )
    VALUES (
        v_membership_user_id,
        p_university_id,
        NULL,
        'student',
        v_actor_id,
        TRUE,
        NULL
    );

    -- 13. Record audit event.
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
        'administration',
        'student_membership_request_approved',
        'university_membership',
        p_membership_id,
        pg_catalog.jsonb_build_object(
            'student_user_id', v_membership_user_id,
            'membership_status', 'active',
            'approved_at', v_approved_at
        )
    );

    -- 14. Return approved membership ID.
    RETURN p_membership_id;
END;
$$;

ALTER FUNCTION app_private.approve_student_membership_request(
    UUID,
    UUID
)
OWNER TO classroom_security_owner;

REVOKE ALL ON FUNCTION
    app_private.approve_student_membership_request(UUID, UUID)
FROM PUBLIC;

GRANT EXECUTE ON FUNCTION
    app_private.approve_student_membership_request(UUID, UUID)
TO classroom_app;


-- migration 033 already grants classroom_security_owner the required table
-- permissions and has SET ROLE classroom_security_owner active at this point.

-- Creates an invitation and returns the plaintext token only to the API process.
CREATE OR REPLACE FUNCTION app_private.create_lecturer_invitation(
    p_university_id UUID,
    p_email TEXT,
    p_staff_id VARCHAR(100),
    p_department_id UUID DEFAULT NULL
)
RETURNS TABLE (
    invitation_id UUID,
    recipient_email TEXT,
    invitation_token TEXT,
    university_name TEXT,
    invitation_expires_at TIMESTAMPTZ
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $fn$
DECLARE
    v_actor UUID;
    v_verified_user UUID;
    v_verified_university UUID;
    v_email TEXT;
    v_staff_id VARCHAR(100);
    v_token TEXT;
    v_hash TEXT;
    v_university_name TEXT;
    v_university_status TEXT;
    v_department_active BOOLEAN;
    v_admin_assignment UUID;
    v_invitation_id UUID;
    v_expires TIMESTAMPTZ;
BEGIN
    v_actor := app_private.current_user_id();
    IF v_actor IS NULL THEN
        RAISE EXCEPTION 'An active, verified account is required.' USING ERRCODE = '42501';
    END IF;
    SELECT verified.verified_user_id, verified.verified_university_id
      INTO v_verified_user, v_verified_university
      FROM app_private.verify_identity_token(
        pg_catalog.current_setting('app.identity_token', true)
      ) AS verified;
    IF v_verified_user IS DISTINCT FROM v_actor
       OR v_verified_university IS DISTINCT FROM p_university_id THEN
        RAISE EXCEPTION 'The authenticated university context is invalid.' USING ERRCODE = '42501';
    END IF;
    IF p_university_id IS NULL THEN
        RAISE EXCEPTION 'University ID is required.' USING ERRCODE = '22023';
    END IF;
    v_email := pg_catalog.lower(pg_catalog.btrim(p_email));
    v_staff_id := NULLIF(pg_catalog.btrim(p_staff_id), '');
    IF v_email IS NULL OR v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'
       OR pg_catalog.length(v_email) > 255 THEN
        RAISE EXCEPTION 'A valid email address is required.' USING ERRCODE = '22023';
    END IF;
    IF v_staff_id IS NULL OR pg_catalog.length(v_staff_id) > 100 THEN
        RAISE EXCEPTION 'A valid staff ID is required.' USING ERRCODE = '22023';
    END IF;
    IF NOT app_private.has_university_role('university_admin', p_university_id, NULL) THEN
        RAISE EXCEPTION 'University Admin authorization is required.' USING ERRCODE = '42501';
    END IF;
    -- Serialize invitation creation and acceptance for this university/email.
    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(p_university_id::TEXT || ':' || v_email, 0)
    );

    SELECT ra.id INTO v_admin_assignment
      FROM public.role_assignments ra
     WHERE ra.user_id = v_actor AND ra.university_id = p_university_id
       AND ra.role = 'university_admin' AND ra.department_id IS NULL
       AND ra.is_active AND ra.revoked_at IS NULL
     FOR SHARE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'University Admin authorization is required.' USING ERRCODE = '42501';
    END IF;
    SELECT u.name, u.status::TEXT INTO v_university_name, v_university_status
      FROM public.universities u WHERE u.id = p_university_id FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'University not found.' USING ERRCODE = 'P0002'; END IF;
    IF v_university_status <> 'active' THEN
        RAISE EXCEPTION 'University is not active.' USING ERRCODE = '23514';
    END IF;
    IF p_department_id IS NOT NULL THEN
        SELECT d.is_active INTO v_department_active
          FROM public.departments d
         WHERE d.id = p_department_id AND d.university_id = p_university_id
         FOR SHARE;
        IF NOT FOUND THEN RAISE EXCEPTION 'Department does not belong to this university.' USING ERRCODE = '23503'; END IF;
        IF v_department_active IS NOT TRUE THEN RAISE EXCEPTION 'Department is inactive.' USING ERRCODE = '23514'; END IF;
    END IF;

    -- Do not invite an email that already belongs to an active lecturer.
    IF EXISTS (
        SELECT 1
        FROM public.role_assignments ra
        WHERE ra.user_id IN (
            SELECT u.id
            FROM public.users u
            WHERE pg_catalog.lower(u.email) = v_email
        )
          AND ra.university_id = p_university_id
          AND ra.role = 'lecturer'
          AND ra.is_active
          AND ra.revoked_at IS NULL
    ) THEN
        RAISE EXCEPTION
            'This email already belongs to an active lecturer at this university.'
            USING ERRCODE = '23505';
    END IF;
    UPDATE public.lecturer_invitations
       SET status = 'expired'
    WHERE university_id = p_university_id
       AND pg_catalog.lower(email) = v_email
       AND status = 'pending'
       AND expires_at <= clock_timestamp();
    IF EXISTS (
        SELECT 1
        FROM public.lecturer_invitations li
        WHERE li.university_id = p_university_id
          AND pg_catalog.lower(li.email) = v_email
          AND li.status = 'pending'
          AND li.expires_at > clock_timestamp()
    ) THEN
        RAISE EXCEPTION
            'A pending invitation already exists for this email.'
            USING ERRCODE = '23505';
    END IF;
    v_token := pg_catalog.encode(public.gen_random_bytes(32), 'hex');
    v_hash := pg_catalog.encode(public.digest(v_token, 'sha256'), 'hex');
    v_expires := clock_timestamp() + INTERVAL '7 days';
    INSERT INTO public.lecturer_invitations(
        university_id, email, staff_id, department_id,
        invitation_token_hash, status, invited_by, expires_at, created_at
    ) VALUES (
        p_university_id, v_email, v_staff_id, p_department_id,
        v_hash, 'pending', v_actor, v_expires, clock_timestamp()
    ) RETURNING id INTO v_invitation_id;
    INSERT INTO public.audit_logs(
        university_id, actor_user_id, event_category, event_type,
        resource_type, resource_id, metadata
    ) VALUES (
        p_university_id, v_actor, 'administration', 'lecturer_invitation_created',
        'lecturer_invitation', v_invitation_id,
        pg_catalog.jsonb_build_object('email', v_email, 'staff_id', v_staff_id,
          'department_id', p_department_id, 'expires_at', v_expires)
    );
    RETURN QUERY SELECT v_invitation_id, v_email, v_token, v_university_name, v_expires;
END;
$fn$;

CREATE OR REPLACE FUNCTION app_private.accept_lecturer_invitation(p_token TEXT)
RETURNS TABLE (
    invitation_id UUID,
    university_id UUID,
    university_name TEXT,
    staff_id VARCHAR(100),
    department_id UUID,
    accepted_at TIMESTAMPTZ
)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $fn$
DECLARE
    v_actor UUID;
    v_verified_user UUID;
    v_verified_university UUID;
    v_email TEXT;
    v_account_status TEXT;
    v_email_verified_at TIMESTAMPTZ;
    v_hash TEXT;
    v_invitation public.lecturer_invitations%ROWTYPE;
    v_university_name TEXT;
    v_university_status TEXT;
    v_department_active BOOLEAN;
    v_accepted_at TIMESTAMPTZ;
BEGIN
    v_actor := app_private.current_user_id();
    IF v_actor IS NULL THEN RAISE EXCEPTION 'An active, verified account is required.' USING ERRCODE = '42501'; END IF;
    SELECT verified.verified_user_id, verified.verified_university_id
      INTO v_verified_user, v_verified_university
      FROM app_private.verify_identity_token(pg_catalog.current_setting('app.identity_token', true)) AS verified;
    IF v_verified_user IS DISTINCT FROM v_actor OR v_verified_university IS NOT NULL THEN
        RAISE EXCEPTION 'A valid account-level identity context is required.' USING ERRCODE = '42501';
    END IF;
    IF p_token IS NULL OR p_token !~ '^[a-f0-9]{64}$' THEN
        RAISE EXCEPTION 'Invitation token is invalid or expired.' USING ERRCODE = 'P0002';
    END IF;
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_actor::TEXT, 1));
    SELECT u.email, u.account_status::TEXT, u.email_verified_at
      INTO v_email, v_account_status, v_email_verified_at
      FROM public.users u WHERE u.id = v_actor FOR SHARE;
    IF NOT FOUND OR v_account_status <> 'active' OR v_email_verified_at IS NULL THEN
        RAISE EXCEPTION 'An active account with a verified email is required.' USING ERRCODE = '42501';
    END IF;
    v_hash := pg_catalog.encode(public.digest(p_token, 'sha256'), 'hex');

    -- Read the invitation without locking it, to obtain its university and email.
    SELECT li.*
      INTO v_invitation
      FROM public.lecturer_invitations li
     WHERE li.invitation_token_hash = v_hash;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Invitation token is invalid or expired.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Coordinate with invitation creation for this university/email.
    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(
            v_invitation.university_id::TEXT || ':' || v_invitation.email, 0
        )
    );

    -- Re-read and lock the invitation after acquiring the shared lock.
    SELECT li.*
      INTO v_invitation
      FROM public.lecturer_invitations li
     WHERE li.invitation_token_hash = v_hash
     FOR UPDATE;

    IF NOT FOUND
       OR v_invitation.status <> 'pending'
       OR v_invitation.expires_at <= clock_timestamp()
       OR pg_catalog.lower(v_invitation.email) <> pg_catalog.lower(v_email) THEN
        RAISE EXCEPTION
            'Invitation token is invalid or expired, or does not match your verified email.'
            USING ERRCODE = 'P0002';
    END IF;

    SELECT u.name, u.status::TEXT INTO v_university_name, v_university_status
      FROM public.universities u WHERE u.id = v_invitation.university_id FOR SHARE;
    IF NOT FOUND OR v_university_status <> 'active' THEN
        RAISE EXCEPTION 'The inviting university is no longer active.' USING ERRCODE = '23514';
    END IF;
    IF v_invitation.department_id IS NOT NULL THEN
        SELECT d.is_active INTO v_department_active FROM public.departments d
         WHERE d.id = v_invitation.department_id AND d.university_id = v_invitation.university_id FOR SHARE;
        IF NOT FOUND OR v_department_active IS NOT TRUE THEN
            RAISE EXCEPTION 'The invited department is no longer active.' USING ERRCODE = '23514';
        END IF;
    END IF;
    IF EXISTS (SELECT 1 FROM public.role_assignments ra WHERE ra.user_id = v_actor
       AND ra.university_id = v_invitation.university_id AND ra.role = 'lecturer'
       AND ra.is_active AND ra.revoked_at IS NULL) THEN
        RAISE EXCEPTION 'You already have an active lecturer role at this university.' USING ERRCODE = '23505';
    END IF;
    INSERT INTO public.university_affiliations(university_id, user_id, created_at, updated_at)
    VALUES (v_invitation.university_id, v_actor, clock_timestamp(), clock_timestamp())
    ON CONFLICT ON CONSTRAINT university_affiliations_university_user_unique
DO NOTHING;
    INSERT INTO public.role_assignments(
        user_id, university_id, department_id, role, assigned_by, is_active, revoked_at
    ) VALUES (
        v_actor, v_invitation.university_id,v_invitation.department_id, 'lecturer', v_invitation.invited_by, TRUE, NULL
    );
    v_accepted_at := clock_timestamp();
    UPDATE public.lecturer_invitations SET status = 'accepted', accepted_by = v_actor,
        accepted_at = v_accepted_at WHERE id = v_invitation.id;
    INSERT INTO public.audit_logs(
        university_id, actor_user_id, event_category, event_type,
        resource_type, resource_id, metadata
    ) VALUES (
        v_invitation.university_id, v_actor, 'administration', 'lecturer_invitation_accepted',
        'lecturer_invitation', v_invitation.id,
        pg_catalog.jsonb_build_object('staff_id', v_invitation.staff_id,
          'department_id', v_invitation.department_id, 'accepted_at', v_accepted_at)
    );
    RETURN QUERY SELECT v_invitation.id, v_invitation.university_id,
        v_university_name, v_invitation.staff_id, v_invitation.department_id, v_accepted_at;
END;
$fn$;


ALTER FUNCTION app_private.create_lecturer_invitation(UUID, TEXT, VARCHAR, UUID) OWNER TO classroom_security_owner;
ALTER FUNCTION app_private.accept_lecturer_invitation(TEXT) OWNER TO classroom_security_owner;

REVOKE ALL ON FUNCTION app_private.create_lecturer_invitation(UUID, TEXT, VARCHAR, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.accept_lecturer_invitation(TEXT) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION app_private.create_lecturer_invitation(UUID, TEXT, VARCHAR, UUID) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.accept_lecturer_invitation(TEXT) TO classroom_app;



RESET ROLE;

REVOKE CREATE ON SCHEMA app_private
FROM classroom_security_owner;


COMMIT;
