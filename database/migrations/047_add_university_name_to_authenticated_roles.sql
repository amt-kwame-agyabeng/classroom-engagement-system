-- Add university names to authenticated role objects.
-- Replaces the existing function without changing its security model.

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
            un.name AS university_name,
            ra.department_id
        FROM public.role_assignments AS ra
        LEFT JOIN public.universities AS un
          ON un.id = ra.university_id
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
            un.name AS university_name,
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
            un.name AS university_name,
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
                'universityName', role_entries.university_name,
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
