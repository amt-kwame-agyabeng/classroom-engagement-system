BEGIN;

GRANT EXECUTE ON FUNCTION app_private.current_user_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.current_university_id()
TO classroom_security_owner;

GRANT EXECUTE ON FUNCTION app_private.has_university_role(TEXT, UUID, UUID)
TO classroom_security_owner;

GRANT USAGE, CREATE ON SCHEMA app_private
TO classroom_security_owner;

SET ROLE classroom_security_owner;

DO $migration$
DECLARE
    v_function_name TEXT;
    v_function_oid REGPROCEDURE;
    v_definition TEXT;
    v_old_check TEXT;
    v_new_check TEXT;
    v_functions TEXT[] := ARRAY[
        'app_private.create_curriculum_version(uuid,uuid,text,date,date,text)',
        'app_private.list_curriculum_versions(uuid,uuid)',
        'app_private.get_curriculum_version(uuid,uuid,uuid)',
        'app_private.update_curriculum_version(uuid,uuid,uuid,text,text,date,date)',
        'app_private.set_current_curriculum_version(uuid,uuid,uuid)'
    ];
BEGIN
    v_old_check := $old$
    IF NOT COALESCE(
        app_private.has_university_role(
            'department_admin',
            p_university_id,
            v_department_id
        ),
        FALSE
    ) THEN
        RAISE EXCEPTION
            'You are not assigned to manage this department.'
            USING ERRCODE = '42501';
    END IF;
$old$;

    v_new_check := $new$
    IF NOT (
        COALESCE(
            app_private.has_university_role(
                'university_admin',
                p_university_id,
                NULL
            ),
            FALSE
        )
        OR COALESCE(
            app_private.has_university_role(
                'department_admin',
                p_university_id,
                v_department_id
            ),
            FALSE
        )
    ) THEN
        RAISE EXCEPTION
            'You are not authorized to manage this programme.'
            USING ERRCODE = '42501';
    END IF;
$new$;

    FOREACH v_function_name IN ARRAY v_functions
    LOOP
        v_function_oid := to_regprocedure(v_function_name);

        IF v_function_oid IS NULL THEN
            RAISE EXCEPTION
                'Expected curriculum function does not exist: %',
                v_function_name;
        END IF;

        v_definition := pg_get_functiondef(v_function_oid);

        IF strpos(v_definition, v_old_check) = 0 THEN
            RAISE EXCEPTION
                'Expected Department Admin authorization block was not found in %',
                v_function_name;
        END IF;

        v_definition := replace(
            v_definition,
            v_old_check,
            v_new_check
        );

        EXECUTE v_definition;
    END LOOP;
END;
$migration$;

RESET ROLE;

REVOKE CREATE ON SCHEMA app_private
FROM classroom_security_owner;

COMMIT;
