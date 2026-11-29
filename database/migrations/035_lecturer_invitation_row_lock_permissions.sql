BEGIN;

GRANT UPDATE (id)
ON public.role_assignments
TO classroom_security_owner;

GRANT UPDATE (id)
ON public.universities
TO classroom_security_owner;

GRANT UPDATE (id)
ON public.departments
TO classroom_security_owner;

COMMIT;
