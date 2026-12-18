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
    v_functions TEXT[] := ARRAY[
        'app_private.add_programme_course(uuid,uuid,uuid,uuid,uuid,smallint,boolean)',
        'app_private.list_programme_courses(uuid,uuid,uuid)',
        'app_private.get_programme_course(uuid,uuid,uuid,uuid)',
        'app_private.update_programme_course(uuid,uuid,uuid,uuid,uuid,smallint,boolean)',
        'app_private.remove_programme_course(uuid,uuid,uuid,uuid)'
    ];

    v_messages TEXT[] := ARRAY[
        'Not authorized to manage courses for this programme',
        'Not authorized to view courses for this programme',
        'Not authorized to view courses for this programme',
        'Not authorized to manage this programme',
        'Not authorized to manage this programme'
    ];

    v_pattern TEXT := $pattern$IF NOT app_private\.has_university_role\(\s*'department_admin',\s*p_university_id,\s*v_department_id\s*\)\s*THEN\s*RAISE EXCEPTION\s*'[^']+'\s*USING ERRCODE = '42501';\s*END IF;$pattern$;

    v_function_oid REGPROCEDURE;
    v_definition TEXT;
    v_new_check TEXT;
    i INTEGER;
BEGIN
    FOR i IN 1..array_length(v_functions, 1)
    LOOP
        v_function_oid := to_regprocedure(v_functions[i]);

        IF v_function_oid IS NULL THEN
            RAISE EXCEPTION
                'Expected programme course function does not exist: %',
                v_functions[i];
        END IF;

        v_definition := replace(
            pg_get_functiondef(v_function_oid),
            chr(13),
            ''
        );

        IF regexp_count(v_definition, v_pattern) <> 1 THEN
            RAISE EXCEPTION
                'Expected exactly one Department Admin authorization block in %, found %',
                v_functions[i],
                regexp_count(v_definition, v_pattern);
        END IF;

        v_new_check := format(
            $new$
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
    RAISE EXCEPTION %s
        USING ERRCODE = '42501';
END IF;
$new$,
            quote_literal(v_messages[i])
        );

        v_definition := regexp_replace(
            v_definition,
            v_pattern,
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
