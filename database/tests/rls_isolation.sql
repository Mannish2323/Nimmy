-- Run only against the disposable CI database after migrations 001..016.
-- Uses real PostgreSQL RLS, non-superuser roles, and distinct profile/auth IDs.
-- All fixture rows, helper functions, and grants are rolled back.
\set ON_ERROR_STOP on
BEGIN;

-- Give test roles table privileges deliberately: isolation must come from RLS.
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO anon, authenticated;

DO $$
DECLARE unprotected TEXT;
BEGIN
    SELECT string_agg(c.relname, ', ') INTO unprotected
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relkind = 'r' AND NOT c.relrowsecurity;
    IF unprotected IS NOT NULL THEN
        RAISE EXCEPTION 'Product tables without RLS: %', unprotected;
    END IF;
END;
$$;

INSERT INTO public.users (id, auth_id, email, display_name) VALUES
    ('10000000-0000-4000-8000-000000000001', '20000000-0000-4000-8000-000000000001', 'owner-a@fixture.invalid', 'Fixture A'),
    ('10000000-0000-4000-8000-000000000002', '20000000-0000-4000-8000-000000000002', 'owner-b@fixture.invalid', 'Fixture B');

CREATE TEMP TABLE rls_cases (
    position INTEGER, table_name TEXT PRIMARY KEY, row_data JSONB, mutable BOOLEAN DEFAULT TRUE
);
INSERT INTO rls_cases (position, table_name, row_data, mutable) VALUES
    (1, 'projects', '{"title":"Fixture project"}', TRUE),
    (2, 'tasks', '{"title":"Fixture task","project_id":"30000000-0000-4000-8000-000000000001"}', TRUE),
    (3, 'calendar_events', '{"title":"Fixture event","start_time":"2026-01-01T12:00:00Z","task_id":"30000000-0000-4000-8000-000000000001"}', TRUE),
    (4, 'notes', '{"title":"Fixture note","project_id":"30000000-0000-4000-8000-000000000001"}', TRUE),
    (5, 'recordings', '{"file_url":"https://fixture.invalid/audio"}', TRUE),
    (6, 'transcripts', '{"full_text":"Fixture transcript","recording_id":"30000000-0000-4000-8000-000000000001"}', TRUE),
    (7, 'ai_conversations', '{"title":"Fixture conversation"}', TRUE),
    (8, 'messages', '{"role":"user","content":"Fixture message","conversation_id":"30000000-0000-4000-8000-000000000001"}', TRUE),
    (9, 'automations', '{"name":"Fixture rule","trigger_type":"once","action_type":"daily_briefing"}', TRUE),
    (10, 'memory_items', '{"category":"knowledge","content":"Fixture enhanced memory"}', TRUE),
    (11, 'feedback_events', '{"session_id":"fixture","is_positive":true}', TRUE),
    (12, 'corrections', '{"original_data":"Fixture old","corrected_data":"Fixture new"}', TRUE),
    (13, 'audit_events', '{"action_type":"fixture","tool_name":"fixture","execution_status":"success"}', FALSE),
    (14, 'memories', '{"content":"Fixture memory"}', TRUE),
    (15, 'reminders', '{"title":"Fixture reminder","remind_at":"2026-01-01T12:00:00Z","task_id":"30000000-0000-4000-8000-000000000001","event_id":"30000000-0000-4000-8000-000000000001"}', TRUE),
    (16, 'audit_logs', '{"action_type":"fixture","tool_name":"fixture","request_id":"50000000-0000-4000-8000-000000000001","source":"text","status":"proposed"}', FALSE),
    (17, 'user_preferences', '{}', TRUE),
    (18, 'device_sessions', '{"platform":"android","device_id":"fixture-phone"}', TRUE);
GRANT SELECT ON rls_cases TO anon, authenticated;

-- Dynamic fixture helper preserves column defaults, and SECURITY INVOKER means
-- every insert is checked as the current authenticated/anonymous test role.
CREATE FUNCTION public._nimmy_test_insert(target_table TEXT, payload JSONB)
RETURNS VOID LANGUAGE plpgsql SECURITY INVOKER AS $$
DECLARE columns_sql TEXT;
BEGIN
    SELECT string_agg(format('%I', key), ',' ORDER BY key) INTO columns_sql
    FROM jsonb_object_keys(payload) AS keys(key);
    EXECUTE format(
        'INSERT INTO public.%I (%s) SELECT %s FROM jsonb_populate_record(NULL::public.%I, $1)',
        target_table, columns_sql, columns_sql, target_table
    ) USING payload;
END;
$$;

DO $$
DECLARE item RECORD; owner_number INTEGER; profile_id TEXT; record_id TEXT; payload JSONB; parent_key TEXT;
BEGIN
    FOR owner_number IN 1..2 LOOP
        profile_id := '10000000-0000-4000-8000-00000000000' || owner_number;
        record_id := '30000000-0000-4000-8000-00000000000' || owner_number;
        FOR item IN SELECT * FROM rls_cases ORDER BY position LOOP
            payload := item.row_data || jsonb_build_object('id', record_id, 'user_id', profile_id);
            FOREACH parent_key IN ARRAY ARRAY['project_id','task_id','event_id','recording_id','conversation_id'] LOOP
                IF payload ? parent_key THEN
                    payload := jsonb_set(payload, ARRAY[parent_key], to_jsonb(record_id));
                END IF;
            END LOOP;
            PERFORM public._nimmy_test_insert(item.table_name, payload);
        END LOOP;
    END LOOP;
END;
$$;

SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000001', TRUE);
DO $$
DECLARE item RECORD; affected INTEGER; visible INTEGER; payload JSONB;
BEGIN
    IF (SELECT count(*) FROM public.users) <> 1 OR NOT EXISTS (
        SELECT 1 FROM public.users WHERE id = '10000000-0000-4000-8000-000000000001'
    ) THEN
        RAISE EXCEPTION 'Profile ownership does not map auth subject to users.id';
    END IF;
    FOR item IN SELECT * FROM rls_cases ORDER BY position LOOP
        EXECUTE format('SELECT count(*) FROM public.%I', item.table_name) INTO visible;
        IF visible <> 1 THEN RAISE EXCEPTION '% leaked/missed owner rows: %', item.table_name, visible; END IF;

        EXECUTE format('UPDATE public.%I SET user_id = user_id WHERE id = $1', item.table_name)
            USING '30000000-0000-4000-8000-000000000002'::UUID;
        GET DIAGNOSTICS affected = ROW_COUNT;
        IF affected <> 0 THEN RAISE EXCEPTION '% allowed cross-owner update', item.table_name; END IF;
        EXECUTE format('DELETE FROM public.%I WHERE id = $1', item.table_name)
            USING '30000000-0000-4000-8000-000000000002'::UUID;
        GET DIAGNOSTICS affected = ROW_COUNT;
        IF affected <> 0 THEN RAISE EXCEPTION '% allowed cross-owner delete', item.table_name; END IF;

        payload := item.row_data || jsonb_build_object(
            'id', '40000000-0000-4000-8000-000000000001',
            'user_id', '10000000-0000-4000-8000-000000000002'
        );
        BEGIN
            PERFORM public._nimmy_test_insert(item.table_name, payload);
            RAISE EXCEPTION '% allowed cross-owner insert', item.table_name;
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;

        EXECUTE format('UPDATE public.%I SET user_id = user_id WHERE id = $1', item.table_name)
            USING '30000000-0000-4000-8000-000000000001'::UUID;
        GET DIAGNOSTICS affected = ROW_COUNT;
        IF affected <> (CASE WHEN item.mutable THEN 1 ELSE 0 END) THEN
            RAISE EXCEPTION '% owner update/audit immutability failed', item.table_name;
        END IF;
        IF item.mutable THEN
            BEGIN
                EXECUTE format('UPDATE public.%I SET user_id = $1 WHERE id = $2', item.table_name)
                    USING '10000000-0000-4000-8000-000000000002'::UUID,
                          '30000000-0000-4000-8000-000000000001'::UUID;
                RAISE EXCEPTION '% allowed ownership reassignment', item.table_name;
            EXCEPTION WHEN insufficient_privilege THEN NULL;
            END;
        ELSE
            EXECUTE format('DELETE FROM public.%I WHERE id = $1', item.table_name)
                USING '30000000-0000-4000-8000-000000000001'::UUID;
            GET DIAGNOSTICS affected = ROW_COUNT;
            IF affected <> 0 THEN RAISE EXCEPTION '% allowed audit deletion', item.table_name; END IF;
        END IF;

        -- user_preferences has a unique owner, already covered by owner update.
        IF item.table_name <> 'user_preferences' THEN
            payload := jsonb_set(payload, '{user_id}', '"10000000-0000-4000-8000-000000000001"');
            PERFORM public._nimmy_test_insert(item.table_name, payload);
            IF item.mutable THEN
                EXECUTE format('DELETE FROM public.%I WHERE id = $1', item.table_name)
                    USING '40000000-0000-4000-8000-000000000001'::UUID;
                GET DIAGNOSTICS affected = ROW_COUNT;
                IF affected <> 1 THEN RAISE EXCEPTION '% owner delete failed', item.table_name; END IF;
            END IF;
        END IF;
    END LOOP;
END;
$$;

-- Owned rows cannot be attached to another owner's parent record either.
DO $$
DECLARE link RECORD;
BEGIN
    FOR link IN SELECT * FROM (VALUES
        ('tasks','project_id'), ('tasks','parent_task_id'), ('notes','project_id'),
        ('calendar_events','task_id'), ('transcripts','recording_id'),
        ('messages','conversation_id'), ('memory_items','superseded_by'),
        ('reminders','task_id'), ('reminders','event_id')
    ) AS links(table_name, column_name) LOOP
        BEGIN
            EXECUTE format('UPDATE public.%I SET %I = $1 WHERE id = $2', link.table_name, link.column_name)
                USING '30000000-0000-4000-8000-000000000002'::UUID,
                      '30000000-0000-4000-8000-000000000001'::UUID;
            RAISE EXCEPTION 'Cross-owner link allowed: %.%', link.table_name, link.column_name;
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
    END LOOP;
END;
$$;

SELECT set_config('request.jwt.claim.sub', '20000000-0000-4000-8000-000000000002', TRUE);
DO $$
DECLARE item RECORD; visible INTEGER;
BEGIN
    FOR item IN SELECT * FROM rls_cases LOOP
        EXECUTE format('SELECT count(*) FROM public.%I', item.table_name) INTO visible;
        IF visible <> 1 THEN RAISE EXCEPTION '% failed second-owner isolation', item.table_name; END IF;
    END LOOP;
    IF (SELECT count(*) FROM public.users) <> 1 THEN RAISE EXCEPTION 'Second owner profile leak'; END IF;
END;
$$;

SET LOCAL ROLE anon;
SELECT set_config('request.jwt.claim.sub', '', TRUE);
DO $$
DECLARE item RECORD; visible INTEGER;
BEGIN
    FOR item IN SELECT * FROM rls_cases LOOP
        EXECUTE format('SELECT count(*) FROM public.%I', item.table_name) INTO visible;
        IF visible <> 0 THEN RAISE EXCEPTION '% allowed anonymous reads', item.table_name; END IF;
        BEGIN
            PERFORM public._nimmy_test_insert(item.table_name, item.row_data || jsonb_build_object(
                'id', '60000000-0000-4000-8000-000000000001',
                'user_id', '10000000-0000-4000-8000-000000000001'
            ));
            RAISE EXCEPTION '% allowed anonymous writes', item.table_name;
        EXCEPTION WHEN insufficient_privilege THEN NULL;
        END;
    END LOOP;
    IF (SELECT count(*) FROM public.users) <> 0 THEN RAISE EXCEPTION 'Anonymous profile leak'; END IF;
END;
$$;

RESET ROLE;
ROLLBACK;
\echo 'RLS assertions passed: two owners, anonymous denial, CRUD, linked records, append-only audit. Fixtures rolled back.'
