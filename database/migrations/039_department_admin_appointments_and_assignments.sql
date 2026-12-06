
-- =========================================================
-- 039: DEPARTMENT ADMIN APPOINTMENTS AND ASSIGNMENTS
--
-- Introduces university-level Department Admin appointments
-- and department-level assignments.
--
-- This migration is a draft. Do not apply until reviewed.
-- =========================================================

BEGIN;

-- ---------------------------------------------------------
-- 1. UNIVERSITY-LEVEL DEPARTMENT ADMIN APPOINTMENTS
--
-- An appointment can exist before any departments exist.
-- One user can have only one active appointment per university.
-- ---------------------------------------------------------

CREATE TABLE public.department_admin_appointments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    university_id UUID NOT NULL,
    user_id UUID NOT NULL,

    appointed_by UUID NOT NULL
        REFERENCES public.users(id) ON DELETE RESTRICT,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    appointed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    revoked_at TIMESTAMPTZ,

    CONSTRAINT department_admin_appointments_university_fk
        FOREIGN KEY (university_id)
        REFERENCES public.universities(id)
        ON DELETE RESTRICT,

    CONSTRAINT department_admin_appointments_affiliation_fk
        FOREIGN KEY (university_id, user_id)
        REFERENCES public.university_affiliations(university_id, user_id)
        ON DELETE RESTRICT,

    CONSTRAINT department_admin_appointments_id_university_unique
        UNIQUE (id, university_id),

    CONSTRAINT department_admin_appointments_status_check
        CHECK (is_active = (revoked_at IS NULL))
);

CREATE UNIQUE INDEX department_admin_appointments_active_unique
    ON public.department_admin_appointments (university_id, user_id)
    WHERE is_active = TRUE AND revoked_at IS NULL;

CREATE INDEX department_admin_appointments_user_idx
    ON public.department_admin_appointments (user_id, university_id);

CREATE INDEX department_admin_appointments_university_idx
    ON public.department_admin_appointments (university_id)
    WHERE is_active = TRUE AND revoked_at IS NULL;


-- ---------------------------------------------------------
-- 2. DEPARTMENT-LEVEL ASSIGNMENTS
--
-- An appointment can have multiple department assignments.
-- A department can have multiple Department Admins.
-- ---------------------------------------------------------

CREATE TABLE public.department_admin_department_assignments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    appointment_id UUID NOT NULL,
    university_id UUID NOT NULL,
    department_id UUID NOT NULL,

    assigned_by UUID NOT NULL
        REFERENCES public.users(id) ON DELETE RESTRICT,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    assigned_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    revoked_at TIMESTAMPTZ,

    CONSTRAINT department_admin_assignments_appointment_fk
        FOREIGN KEY (appointment_id, university_id)
        REFERENCES public.department_admin_appointments(id, university_id)
        ON DELETE RESTRICT,

    CONSTRAINT department_admin_assignments_department_fk
        FOREIGN KEY (department_id, university_id)
        REFERENCES public.departments(id, university_id)
        ON DELETE RESTRICT,

    CONSTRAINT department_admin_assignments_status_check
        CHECK (is_active = (revoked_at IS NULL))
);

CREATE UNIQUE INDEX department_admin_assignments_active_unique
    ON public.department_admin_department_assignments
        (appointment_id, department_id)
    WHERE is_active = TRUE AND revoked_at IS NULL;

CREATE INDEX department_admin_assignments_department_idx
    ON public.department_admin_department_assignments
        (department_id, university_id)
    WHERE is_active = TRUE AND revoked_at IS NULL;

CREATE INDEX department_admin_assignments_appointment_idx
    ON public.department_admin_department_assignments
        (appointment_id, university_id)
    WHERE is_active = TRUE AND revoked_at IS NULL;


-- Full indexes support foreign-key checks across active
-- and historical records.

CREATE INDEX department_admin_appointments_affiliation_fk_idx
    ON public.department_admin_appointments
        (university_id, user_id);

CREATE INDEX department_admin_appointments_appointed_by_idx
    ON public.department_admin_appointments
        (appointed_by);

CREATE INDEX department_admin_assignments_appointment_fk_idx
    ON public.department_admin_department_assignments
        (appointment_id, university_id);

CREATE INDEX department_admin_assignments_department_fk_idx
    ON public.department_admin_department_assignments
        (department_id, university_id);

CREATE INDEX department_admin_assignments_assigned_by_idx
    ON public.department_admin_department_assignments
        (assigned_by);

-- ---------------------------------------------------------
-- 3. UPDATE ROLE ASSIGNMENT SCOPE
--
-- Department Admin privileges are now represented by the
-- appointment and assignment tables, not role_assignments.
--
-- The role allowlist remains unchanged for compatibility.
-- Other role scopes remain unchanged.
-- ---------------------------------------------------------

ALTER TABLE public.role_assignments
    DROP CONSTRAINT role_assignments_scope_check;

ALTER TABLE public.role_assignments
    ADD CONSTRAINT role_assignments_scope_check
    CHECK (
        (
            role = 'platform_admin'
            AND university_id IS NULL
            AND department_id IS NULL
        )
        OR
        (
            role = 'university_admin'
            AND university_id IS NOT NULL
            AND department_id IS NULL
        )
        OR
        (
            role IN ('lecturer', 'student')
            AND university_id IS NOT NULL
            AND department_id IS NULL
        )
    );



-- ---------------------------------------------------------
-- 4. LEAST-PRIVILEGE TABLE PERMISSIONS
--
-- Only SECURITY DEFINER functions owned by
-- classroom_security_owner will access these tables.
--
-- classroom_app receives no direct table privileges.
-- ---------------------------------------------------------

-- Department Admin appointments
GRANT SELECT (
    id,
    university_id,
    user_id,
    appointed_by,
    is_active,
    appointed_at,
    revoked_at
)
ON public.department_admin_appointments
TO classroom_security_owner;

GRANT INSERT (
    university_id,
    user_id,
    appointed_by
)
ON public.department_admin_appointments
TO classroom_security_owner;

GRANT UPDATE (
    is_active,
    revoked_at
)
ON public.department_admin_appointments
TO classroom_security_owner;


-- Department Admin department assignments
GRANT SELECT (
    id,
    appointment_id,
    university_id,
    department_id,
    assigned_by,
    is_active,
    assigned_at,
    revoked_at
)
ON public.department_admin_department_assignments
TO classroom_security_owner;

GRANT INSERT (
    appointment_id,
    university_id,
    department_id,
    assigned_by
)
ON public.department_admin_department_assignments
TO classroom_security_owner;

GRANT UPDATE (
    is_active,
    revoked_at
)
ON public.department_admin_department_assignments
TO classroom_security_owner;



-- ---------------------------------------------------------
-- 5. UPDATE UNIVERSITY IDENTITY CONTEXT
--
-- Department Admin university context now comes from an
-- active appointment, not role_assignments.
--
-- Existing University Admin, Lecturer, Student and
-- Platform Admin context rules are preserved.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.current_university_id()
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog'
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
          -- University Admins and Lecturers retain their
          -- existing role-assignment and affiliation path.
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
                    'lecturer'
                )
                AND assignment.is_active = TRUE
                AND assignment.revoked_at IS NULL
          )

          OR

          -- Department Admins use their university-level
          -- appointment, whether or not they have assignments.
          EXISTS (
              SELECT 1
              FROM public.department_admin_appointments AS appointment
              WHERE appointment.user_id = verified.verified_user_id
                AND appointment.university_id = verified.verified_university_id
                AND appointment.is_active = TRUE
                AND appointment.revoked_at IS NULL
          )

          OR

          -- Preserve active student membership context.
          EXISTS (
              SELECT 1
              FROM public.university_memberships AS membership
              WHERE membership.user_id = verified.verified_user_id
                AND membership.university_id = verified.verified_university_id
                AND membership.membership_status = 'active'
                AND membership.deactivated_at IS NULL
          )

          OR

          -- Preserve Platform Admin context.
          EXISTS (
              SELECT 1
              FROM public.role_assignments AS assignment
              WHERE assignment.user_id = verified.verified_user_id
                AND assignment.role = 'platform_admin'
                AND assignment.university_id IS NULL
                AND assignment.department_id IS NULL
                AND assignment.is_active = TRUE
                AND assignment.revoked_at IS NULL
          )
      )
    LIMIT 1;
$function$;



-- ---------------------------------------------------------
-- 6. UPDATE UNIVERSITY ROLE AUTHORIZATION
--
-- Department Admin university access requires an active
-- appointment.
--
-- Department Admin department access additionally requires
-- an active assignment to that specific department.
--
-- Other role authorization rules remain unchanged.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.has_university_role(
    p_role TEXT,
    p_university_id UUID,
    p_department_id UUID DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
    SELECT
        app_private.current_user_id() IS NOT NULL
        AND p_university_id IS NOT NULL
        AND p_university_id = app_private.current_university_id()
        AND p_role IN (
            'university_admin',
            'department_admin',
            'lecturer',
            'student'
        )

        -- Only active universities can authorize university roles.
        AND EXISTS (
            SELECT 1
            FROM public.universities AS university
            WHERE university.id = p_university_id
              AND university.status = 'active'
        )

        AND (
            -- Department Admin authorization uses appointments
            -- and, when department-scoped, assignments.
            (
                p_role = 'department_admin'
                AND EXISTS (
                    SELECT 1
                    FROM public.department_admin_appointments AS appointment
                    WHERE appointment.user_id = app_private.current_user_id()
                      AND appointment.university_id = p_university_id
                      AND appointment.is_active = TRUE
                      AND appointment.revoked_at IS NULL
                )
                AND (
                    -- University-level appointment authorization.
                    p_department_id IS NULL

                    OR

                    -- Department-level authorization.
                    EXISTS (
                        SELECT 1
                        FROM public.department_admin_department_assignments AS assignment
                        JOIN public.departments AS department
                          ON department.id = assignment.department_id
                         AND department.university_id = assignment.university_id
                        JOIN public.department_admin_appointments AS appointment
                          ON appointment.id = assignment.appointment_id
                         AND appointment.university_id = assignment.university_id
                        WHERE appointment.user_id = app_private.current_user_id()
                          AND appointment.university_id = p_university_id
                          AND appointment.is_active = TRUE
                          AND appointment.revoked_at IS NULL
                          AND assignment.department_id = p_department_id
                          AND assignment.is_active = TRUE
                          AND assignment.revoked_at IS NULL
                          AND department.is_active = TRUE
                    )
                )
            )

            OR

            -- Preserve existing authorization for all other roles.
            EXISTS (
                SELECT 1
                FROM public.role_assignments AS ra
                WHERE ra.user_id = app_private.current_user_id()
                  AND ra.university_id = p_university_id
                  AND ra.role = p_role
                  AND p_role <> 'department_admin'
                  AND ra.is_active = TRUE
                  AND ra.revoked_at IS NULL

                  AND (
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
            )
        );
$function$;



-- ---------------------------------------------------------
-- 7. UPDATE AUTHENTICATION ROLE GENERATION
--
-- Department Admin roles come from active appointments
-- and department assignments, not role_assignments.
--
-- Every active appointment produces a university-level
-- role entry. Active department assignments produce
-- additional department-scoped entries.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.authenticate_user(
    p_email TEXT,
    p_password TEXT
)
RETURNS TABLE (
    user_id UUID,
    full_name VARCHAR,
    email VARCHAR,
    account_status VARCHAR,
    email_verified_at TIMESTAMPTZ,
    roles JSONB,
    memberships JSONB
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog'
AS $function$
DECLARE
    v_user_id UUID;
    v_full_name VARCHAR;
    v_email VARCHAR;
    v_password_hash TEXT;
    v_hash TEXT;
    v_account_status VARCHAR;
    v_email_verified_at TIMESTAMPTZ;
    v_roles JSONB;
    v_memberships JSONB;
BEGIN
    IF p_email IS NULL OR p_password IS NULL THEN
        RETURN;
    END IF;

    SELECT
        u.id,
        u.full_name,
        u.email,
        u.password_hash,
        u.account_status,
        u.email_verified_at
    INTO
        v_user_id,
        v_full_name,
        v_email,
        v_password_hash,
        v_account_status,
        v_email_verified_at
    FROM public.users AS u
    WHERE lower(u.email) = lower(btrim(p_email))
    LIMIT 1;

    IF NOT FOUND THEN
        RETURN;
    END IF;

    IF left(v_password_hash, 4) = '$2b$' THEN
        v_hash := '$2a$' || substring(v_password_hash FROM 5);
    ELSIF left(v_password_hash, 4) = '$2a$' THEN
        v_hash := v_password_hash;
    ELSE
        RETURN;
    END IF;

    IF public.crypt(p_password, v_hash) IS DISTINCT FROM v_hash THEN
        RETURN;
    END IF;

    -- Collect existing roles and new Department Admin roles.
    WITH role_entries AS (
        -- Preserve existing Platform Admin, Lecturer,
        -- University Admin and Student role generation.
        SELECT
            ra.role,
            ra.university_id,
            ra.department_id
        FROM public.role_assignments AS ra
        WHERE ra.user_id = v_user_id
          AND ra.is_active = TRUE
          AND ra.revoked_at IS NULL
          AND ra.role <> 'department_admin'
          AND (
              (
                  ra.role = 'platform_admin'
                  AND ra.university_id IS NULL
                  AND ra.department_id IS NULL
              )
              OR
              (
                  ra.role = 'lecturer'
                  AND ra.university_id IS NOT NULL
                  AND EXISTS (
                      SELECT 1
                      FROM public.university_affiliations AS ua
                      JOIN public.universities AS un
                        ON un.id = ua.university_id
                      WHERE ua.user_id = v_user_id
                        AND ua.university_id = ra.university_id
                        AND un.status = 'active'
                  )
              )
              OR
              (
                  ra.role NOT IN ('platform_admin', 'lecturer')
                  AND ra.university_id IS NOT NULL
                  AND EXISTS (
                      SELECT 1
                      FROM public.university_memberships AS um
                      JOIN public.universities AS un
                        ON un.id = um.university_id
                      WHERE um.user_id = v_user_id
                        AND um.university_id = ra.university_id
                        AND um.membership_status = 'active'
                        AND um.deactivated_at IS NULL
                        AND un.status = 'active'
                  )
              )
          )

        UNION ALL

        -- Every active appointment produces a university-level
        -- Department Admin role, even with zero assignments.
        SELECT
            'department_admin',
            appointment.university_id,
            NULL::UUID
        FROM public.department_admin_appointments AS appointment
        JOIN public.universities AS un
          ON un.id = appointment.university_id
        WHERE appointment.user_id = v_user_id
          AND appointment.is_active = TRUE
          AND appointment.revoked_at IS NULL
          AND un.status = 'active'

        UNION ALL

        -- Every active assignment produces a department-scoped
        -- Department Admin role.
        SELECT
            'department_admin',
            appointment.university_id,
            assignment.department_id
        FROM public.department_admin_appointments AS appointment
        JOIN public.department_admin_department_assignments AS assignment
          ON assignment.appointment_id = appointment.id
         AND assignment.university_id = appointment.university_id
        JOIN public.departments AS department
          ON department.id = assignment.department_id
         AND department.university_id = assignment.university_id
        JOIN public.universities AS un
          ON un.id = appointment.university_id
        WHERE appointment.user_id = v_user_id
          AND appointment.is_active = TRUE
          AND appointment.revoked_at IS NULL
          AND assignment.is_active = TRUE
          AND assignment.revoked_at IS NULL
          AND department.is_active = TRUE
          AND un.status = 'active'
    )
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'role', role_entries.role,
                'universityId', role_entries.university_id,
                'departmentId', role_entries.department_id
            )
            ORDER BY
                role_entries.role,
                role_entries.university_id NULLS FIRST,
                role_entries.department_id NULLS FIRST
        ),
        '[]'::jsonb
    )
    INTO v_roles
    FROM role_entries;

    -- Preserve existing student membership response.
    SELECT COALESCE(
        jsonb_agg(
            jsonb_build_object(
                'membershipId', um.id,
                'universityId', un.id,
                'universityName', un.name,
                'studentId', um.student_id
            )
            ORDER BY un.name
        ),
        '[]'::jsonb
    )
    INTO v_memberships
    FROM public.university_memberships AS um
    JOIN public.universities AS un
      ON un.id = um.university_id
    WHERE um.user_id = v_user_id
      AND um.membership_status = 'active'
      AND um.deactivated_at IS NULL
      AND un.status = 'active';

    RETURN QUERY
    SELECT
        v_user_id,
        v_full_name,
        v_email,
        v_account_status,
        v_email_verified_at,
        v_roles,
        v_memberships;
END;
$function$;


-- ---------------------------------------------------------
-- 8. DEPARTMENT ADMIN APPOINTMENT WORKFLOWS
-- ---------------------------------------------------------

GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;


-- ---------------------------------------------------------
-- 8.1 APPOINT A DEPARTMENT ADMIN
--
-- An existing active user can be appointed.
-- If the user has no university affiliation, create it
-- in the same transaction as the appointment.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.appoint_department_admin(
    p_university_id UUID,
    p_user_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_appointment_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    -- Verify University Admin authorization.
    IF p_university_id IS NULL
       OR p_user_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    -- The person must already have an active account.
    IF NOT EXISTS (
        SELECT 1
        FROM public.users AS target_user
        WHERE target_user.id = p_user_id
          AND target_user.account_status = 'active'
    ) THEN
        RAISE EXCEPTION 'The selected user does not have an active account.'
            USING ERRCODE = '22023';
    END IF;

    -- Create the university affiliation if it does not exist.
    -- This does not grant Department Admin permissions.
    INSERT INTO public.university_affiliations (
        university_id,
        user_id
    )
    VALUES (
        p_university_id,
        p_user_id
    )
    ON CONFLICT (university_id, user_id)
    DO NOTHING;

    -- Create the university-level appointment.
    INSERT INTO public.department_admin_appointments (
        university_id,
        user_id,
        appointed_by
    )
    VALUES (
        p_university_id,
        p_user_id,
        v_actor_id
    )
    RETURNING id INTO v_appointment_id;

    -- Record the appointment.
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
        'department_admin_appointed',
        'department_admin_appointment',
        v_appointment_id,
        jsonb_build_object(
            'appointed_user_id', p_user_id
        )
    );

    RETURN v_appointment_id;
END;
$function$;


-- ---------------------------------------------------------
-- 8.2 ASSIGN A DEPARTMENT ADMIN TO A DEPARTMENT
--
-- Only an already-appointed Department Admin can be
-- assigned to a department.
--
-- The department row is locked before the appointment row
-- to coordinate with concurrent assignment revocations.
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.assign_department_admin(
    p_university_id UUID,
    p_appointment_id UUID,
    p_department_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_locked_department_id UUID;
    v_department_is_active BOOLEAN;
    v_locked_appointment_id UUID;
    v_appointed_user_id UUID;
    v_assignment_id UUID;
BEGIN
    v_actor_id := app_private.current_user_id();

    -- Verify University Admin authorization.
    IF p_university_id IS NULL
       OR p_appointment_id IS NULL
       OR p_department_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Lock the department first.
    -- This serializes assignment changes for this department.
    SELECT
        department.id,
        department.is_active
    INTO
        v_locked_department_id,
        v_department_is_active
    FROM public.departments AS department
    WHERE department.id = p_department_id
      AND department.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department not found.'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_department_is_active IS NOT TRUE THEN
        RAISE EXCEPTION 'Cannot assign a Department Admin to an inactive department.'
            USING ERRCODE = '22023';
    END IF;

    -- Lock and verify the university-level appointment.
    SELECT
        appointment.id,
        appointment.user_id
    INTO
        v_locked_appointment_id,
        v_appointed_user_id
    FROM public.department_admin_appointments AS appointment
    WHERE appointment.id = p_appointment_id
      AND appointment.university_id = p_university_id
      AND appointment.is_active = TRUE
      AND appointment.revoked_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active Department Admin appointment not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Create the department-level assignment.
    INSERT INTO public.department_admin_department_assignments (
        appointment_id,
        university_id,
        department_id,
        assigned_by
    )
    VALUES (
        v_locked_appointment_id,
        p_university_id,
        v_locked_department_id,
        v_actor_id
    )
    RETURNING id INTO v_assignment_id;

    -- Record the assignment.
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
        'department_admin_assigned',
        'department_admin_department_assignment',
        v_assignment_id,
        jsonb_build_object(
            'appointment_id', v_locked_appointment_id,
            'appointed_user_id', v_appointed_user_id,
            'department_id', v_locked_department_id
        )
    );

    RETURN v_assignment_id;
END;
$function$;

-- ---------------------------------------------------------
-- 8.3 REVOKE A DEPARTMENT ADMIN ASSIGNMENT
--
-- Revokes access to one department without revoking the
-- university-level appointment.
--
-- An active department must retain at least one active
-- Department Admin assignment.
--
-- Lock order:
-- department -> appointment -> assignment
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.revoke_department_admin_assignment(
    p_university_id UUID,
    p_assignment_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_department_id UUID;
    v_department_is_active BOOLEAN;
    v_appointment_id UUID;
    v_appointed_user_id UUID;
    v_locked_assignment_id UUID;
    v_remaining_admins BIGINT;
BEGIN
    v_actor_id := app_private.current_user_id();

    -- Verify University Admin authorization.
    IF p_university_id IS NULL
       OR p_assignment_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Find the department and appointment associated with
    -- this assignment. These identifiers are immutable.
    SELECT
        assignment.department_id,
        assignment.appointment_id
    INTO
        v_department_id,
        v_appointment_id
    FROM public.department_admin_department_assignments AS assignment
    WHERE assignment.id = p_assignment_id
      AND assignment.university_id = p_university_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department Admin assignment not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Lock the department first.
    SELECT
        department.id,
        department.is_active
    INTO
        v_department_id,
        v_department_is_active
    FROM public.departments AS department
    WHERE department.id = v_department_id
      AND department.university_id = p_university_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Lock and verify the appointment second.
    SELECT
        appointment.id,
        appointment.user_id
    INTO
        v_appointment_id,
        v_appointed_user_id
    FROM public.department_admin_appointments AS appointment
    WHERE appointment.id = v_appointment_id
      AND appointment.university_id = p_university_id
      AND appointment.is_active = TRUE
      AND appointment.revoked_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active Department Admin appointment not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Lock and verify the assignment third.
    SELECT assignment.id
    INTO v_locked_assignment_id
    FROM public.department_admin_department_assignments AS assignment
    WHERE assignment.id = p_assignment_id
      AND assignment.appointment_id = v_appointment_id
      AND assignment.university_id = p_university_id
      AND assignment.is_active = TRUE
      AND assignment.revoked_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Department Admin assignment is already inactive or revoked.'
            USING ERRCODE = 'P0002';
    END IF;

    -- An active department must retain another active
    -- Department Admin assignment.
    IF v_department_is_active THEN
        SELECT COUNT(*)
        INTO v_remaining_admins
        FROM public.department_admin_department_assignments AS assignment
        JOIN public.department_admin_appointments AS appointment
          ON appointment.id = assignment.appointment_id
         AND appointment.university_id = assignment.university_id
        WHERE assignment.department_id = v_department_id
          AND assignment.university_id = p_university_id
          AND assignment.id <> v_locked_assignment_id
          AND assignment.is_active = TRUE
          AND assignment.revoked_at IS NULL
          AND appointment.is_active = TRUE
          AND appointment.revoked_at IS NULL;

        IF v_remaining_admins = 0 THEN
            RAISE EXCEPTION
                'Cannot revoke this assignment because the active department must retain at least one active Department Admin.'
                USING ERRCODE = '23514';
        END IF;
    END IF;

    -- Revoke this assignment while retaining its history.
    UPDATE public.department_admin_department_assignments
    SET
        is_active = FALSE,
        revoked_at = clock_timestamp()
    WHERE id = v_locked_assignment_id
      AND university_id = p_university_id;

    -- Record the revocation.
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
        'department_admin_assignment_revoked',
        'department_admin_department_assignment',
        v_locked_assignment_id,
        jsonb_build_object(
            'appointment_id', v_appointment_id,
            'appointed_user_id', v_appointed_user_id,
            'department_id', v_department_id
        )
    );

    RETURN v_locked_assignment_id;
END;
$function$;

-- ---------------------------------------------------------
-- 8.4 REVOKE A DEPARTMENT ADMIN APPOINTMENT
--
-- Revokes the university-level appointment and all active
-- department assignments in one transaction.
--
-- An active department must retain at least one other
-- active Department Admin assignment.
--
-- Lock order:
-- active departments (sorted) -> appointment -> assignments
-- ---------------------------------------------------------

CREATE OR REPLACE FUNCTION app_private.revoke_department_admin_appointment(
    p_university_id UUID,
    p_appointment_id UUID
)
RETURNS UUID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog
AS $function$
DECLARE
    v_actor_id UUID;
    v_appointed_user_id UUID;
    v_locked_appointment_id UUID;
    v_assignment_count BIGINT;
BEGIN
    v_actor_id := app_private.current_user_id();

    -- Verify University Admin authorization.
    IF p_university_id IS NULL
       OR p_appointment_id IS NULL
       OR app_private.current_university_id()
            IS DISTINCT FROM p_university_id
       OR NOT COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
       )
    THEN
        RAISE EXCEPTION 'University Admin authorization is required.'
            USING ERRCODE = '42501';
    END IF;

    -- Lock all active departments in this university in a
    -- consistent order. This prevents concurrent assignment
    -- changes from slipping into the revocation operation.
    PERFORM department.id
    FROM public.departments AS department
    WHERE department.university_id = p_university_id
      AND department.is_active = TRUE
    ORDER BY department.id
    FOR UPDATE OF department;

    -- Lock and verify the university-level appointment.
    SELECT
        appointment.id,
        appointment.user_id
    INTO
        v_locked_appointment_id,
        v_appointed_user_id
    FROM public.department_admin_appointments AS appointment
    WHERE appointment.id = p_appointment_id
      AND appointment.university_id = p_university_id
      AND appointment.is_active = TRUE
      AND appointment.revoked_at IS NULL
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Active Department Admin appointment not found.'
            USING ERRCODE = 'P0002';
    END IF;

    -- Ensure every affected active department will retain
    -- at least one other active Department Admin.
    IF EXISTS (
        SELECT 1
        FROM public.department_admin_department_assignments AS target_assignment
        JOIN public.departments AS department
          ON department.id = target_assignment.department_id
         AND department.university_id = target_assignment.university_id
        WHERE target_assignment.appointment_id = v_locked_appointment_id
          AND target_assignment.university_id = p_university_id
          AND target_assignment.is_active = TRUE
          AND target_assignment.revoked_at IS NULL
          AND department.is_active = TRUE
          AND NOT EXISTS (
              SELECT 1
              FROM public.department_admin_department_assignments AS other_assignment
              JOIN public.department_admin_appointments AS other_appointment
                ON other_appointment.id = other_assignment.appointment_id
               AND other_appointment.university_id = other_assignment.university_id
              WHERE other_assignment.department_id = target_assignment.department_id
                AND other_assignment.university_id = p_university_id
                AND other_assignment.appointment_id <> v_locked_appointment_id
                AND other_assignment.is_active = TRUE
                AND other_assignment.revoked_at IS NULL
                AND other_appointment.is_active = TRUE
                AND other_appointment.revoked_at IS NULL
          )
    ) THEN
        RAISE EXCEPTION
            'Cannot revoke this appointment because one or more active departments would have no remaining active Department Admin.'
            USING ERRCODE = '23514';
    END IF;

    -- Revoke all active assignments while retaining history.
    UPDATE public.department_admin_department_assignments
    SET
        is_active = FALSE,
        revoked_at = clock_timestamp()
    WHERE appointment_id = v_locked_appointment_id
      AND university_id = p_university_id
      AND is_active = TRUE
      AND revoked_at IS NULL;

    GET DIAGNOSTICS v_assignment_count = ROW_COUNT;

    -- Revoke the university-level appointment.
    UPDATE public.department_admin_appointments
    SET
        is_active = FALSE,
        revoked_at = clock_timestamp()
    WHERE id = v_locked_appointment_id
      AND university_id = p_university_id;

    -- Record the appointment revocation.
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
        'department_admin_appointment_revoked',
        'department_admin_appointment',
        v_locked_appointment_id,
        jsonb_build_object(
            'appointed_user_id', v_appointed_user_id,
            'revoked_assignment_count', v_assignment_count
        )
    );

    RETURN v_locked_appointment_id;
END;
$function$;

-- ---------------------------------------------------------
-- 9. FUNCTION EXECUTION PRIVILEGES
-- ---------------------------------------------------------

REVOKE ALL ON FUNCTION app_private.appoint_department_admin(UUID, UUID)
FROM PUBLIC;

REVOKE ALL ON FUNCTION app_private.assign_department_admin(UUID, UUID, UUID)
FROM PUBLIC;

REVOKE ALL ON FUNCTION app_private.revoke_department_admin_assignment(UUID, UUID)
FROM PUBLIC;

REVOKE ALL ON FUNCTION app_private.revoke_department_admin_appointment(UUID, UUID)
FROM PUBLIC;


GRANT EXECUTE ON FUNCTION app_private.appoint_department_admin(UUID, UUID)
TO classroom_app;

GRANT EXECUTE ON FUNCTION app_private.assign_department_admin(UUID, UUID, UUID)
TO classroom_app;

GRANT EXECUTE ON FUNCTION app_private.revoke_department_admin_assignment(UUID, UUID)
TO classroom_app;

GRANT EXECUTE ON FUNCTION app_private.revoke_department_admin_appointment(UUID, UUID)
TO classroom_app;


RESET ROLE;

-- Remove the temporary schema creation privilege.
REVOKE CREATE ON SCHEMA app_private
FROM classroom_security_owner;


COMMIT;
