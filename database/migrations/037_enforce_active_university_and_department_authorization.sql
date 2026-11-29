
BEGIN;

CREATE OR REPLACE FUNCTION app_private.has_university_role(
    p_role TEXT,
    p_university_id UUID,
    p_department_id UUID DEFAULT NULL
)
RETURNS BOOLEAN
LANGUAGE SQL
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
          AND ra.is_active = TRUE
          AND ra.revoked_at IS NULL

          -- Only active universities can authorize university roles.
          AND EXISTS (
              SELECT 1
              FROM public.universities AS university
              WHERE university.id = p_university_id
                AND university.status = 'active'
          )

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
                  AND EXISTS (
                      SELECT 1
                      FROM public.departments AS department
                      WHERE department.id = p_department_id
                        AND department.university_id = p_university_id
                        AND department.is_active = TRUE
                  )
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

COMMIT;
