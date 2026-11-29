-- 034. Transactional email outbox and worker functions
-- Apply only after migration 033, including its lecturer invitation functions,
-- has been reviewed and applied.

BEGIN;

DO $roles$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'classroom_email_worker') THEN
        CREATE ROLE classroom_email_worker NOLOGIN;
    END IF;
END
$roles$;

GRANT USAGE ON SCHEMA app_private TO classroom_email_worker;
GRANT CREATE ON SCHEMA app_private TO classroom_security_owner;
SET ROLE classroom_security_owner;

CREATE TABLE app_private.email_outbox (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    event_type VARCHAR(100) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'processing', 'sent', 'failed')),
    encrypted_payload JSONB,
    attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    available_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    lease_owner UUID,
    lease_expires_at TIMESTAMPTZ,
    sent_at TIMESTAMPTZ,
    last_error VARCHAR(1000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp(),
    CONSTRAINT email_outbox_lease_state_check CHECK (
        (status = 'processing' AND lease_owner IS NOT NULL AND lease_expires_at IS NOT NULL)
        OR (status <> 'processing' AND lease_owner IS NULL AND lease_expires_at IS NULL)
    ),
    CONSTRAINT email_outbox_sent_state_check CHECK (
        (status = 'sent' AND sent_at IS NOT NULL AND encrypted_payload IS NULL)
        OR (status <> 'sent' AND sent_at IS NULL)
    ),
    CONSTRAINT email_outbox_payload_state_check CHECK (
        (status IN ('pending', 'processing') AND encrypted_payload IS NOT NULL)
        OR (status IN ('sent', 'failed') AND encrypted_payload IS NULL)
    )
);

CREATE INDEX email_outbox_pending_idx
    ON app_private.email_outbox (available_at, created_at)
    WHERE status = 'pending';
CREATE INDEX email_outbox_expired_lease_idx
    ON app_private.email_outbox (lease_expires_at)
    WHERE status = 'processing';

-- API-only enqueue function. The API must connect as classroom_app.
CREATE OR REPLACE FUNCTION app_private.enqueue_email_outbox(p_payload JSONB)
RETURNS UUID
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $fn$
DECLARE v_id UUID;
BEGIN
    IF session_user <> 'classroom_app'
       AND NOT pg_catalog.pg_has_role(session_user, 'classroom_app', 'member') THEN
        RAISE EXCEPTION 'Only the application database role can enqueue email.' USING ERRCODE = '42501';
    END IF;
    IF p_payload IS NULL OR pg_catalog.jsonb_typeof(p_payload) <> 'object'
       OR pg_catalog.pg_column_size(p_payload) > 1048576 THEN
        RAISE EXCEPTION 'Invalid email payload.' USING ERRCODE = '22023';
    END IF;
    IF p_payload->>'version' IS DISTINCT FROM '1'
       OR p_payload->>'iv' IS NULL
       OR p_payload->>'authTag' IS NULL
       OR p_payload->>'ciphertext' IS NULL THEN
        RAISE EXCEPTION 'Encrypted email payload is incomplete.' USING ERRCODE = '22023';
    END IF;
    INSERT INTO app_private.email_outbox(event_type, encrypted_payload)
    VALUES ('lecturer_invitation', p_payload)
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$fn$;

-- Worker role can only operate through the three functions below.
CREATE OR REPLACE FUNCTION app_private.claim_email_outbox_jobs(
    p_worker_id UUID, p_batch_size INTEGER DEFAULT 10, p_lease_seconds INTEGER DEFAULT 90
)
RETURNS TABLE(job_id UUID, encrypted_payload JSONB, attempt_number INTEGER)
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $fn$
BEGIN
    IF NOT pg_catalog.pg_has_role(session_user, 'classroom_email_worker', 'member') THEN
        RAISE EXCEPTION 'Email worker role required.' USING ERRCODE = '42501';
    END IF;
    IF p_worker_id IS NULL
       OR p_batch_size IS NULL
       OR p_batch_size NOT BETWEEN 1 AND 50
       OR p_lease_seconds IS NULL
       OR p_lease_seconds NOT BETWEEN 30 AND 600 THEN
        RAISE EXCEPTION 'Invalid worker claim parameters.' USING ERRCODE = '22023';
    END IF;
    UPDATE app_private.email_outbox e SET status = 'failed', encrypted_payload = NULL,
        lease_owner = NULL, lease_expires_at = NULL,
        last_error = 'Maximum delivery attempts reached after expired lease', updated_at = clock_timestamp()
     WHERE e.status = 'processing' AND e.lease_expires_at <= clock_timestamp() AND e.attempts >= 8;
    RETURN QUERY
    WITH candidates AS (
        SELECT e.id FROM app_private.email_outbox e
         WHERE e.attempts < 8 AND (
             (e.status = 'pending' AND e.available_at <= clock_timestamp()) OR
             (e.status = 'processing' AND e.lease_expires_at <= clock_timestamp())
         ) ORDER BY e.available_at, e.created_at
         FOR UPDATE SKIP LOCKED LIMIT p_batch_size
    ), claimed AS (
        UPDATE app_private.email_outbox e SET status = 'processing',
            attempts = e.attempts + 1, lease_owner = p_worker_id,
            lease_expires_at = clock_timestamp() + make_interval(secs => p_lease_seconds),
            updated_at = clock_timestamp()
        FROM candidates c WHERE e.id = c.id
        RETURNING e.id, e.encrypted_payload, e.attempts
    ) SELECT claimed.id, claimed.encrypted_payload, claimed.attempts FROM claimed;
END;
$fn$;

CREATE OR REPLACE FUNCTION app_private.complete_email_outbox_job(p_job_id UUID, p_worker_id UUID)
RETURNS BOOLEAN LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $fn$
DECLARE v_count INTEGER;
BEGIN
    IF NOT pg_catalog.pg_has_role(session_user, 'classroom_email_worker', 'member') THEN
        RAISE EXCEPTION 'Email worker role required.' USING ERRCODE = '42501';
    END IF;
    UPDATE app_private.email_outbox SET status = 'sent', sent_at = clock_timestamp(),
        encrypted_payload = NULL, lease_owner = NULL, lease_expires_at = NULL,
        last_error = NULL, updated_at = clock_timestamp()
     WHERE id = p_job_id
       AND status = 'processing'
       AND lease_owner = p_worker_id
       AND lease_expires_at > clock_timestamp();
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count = 1;
END;
$fn$;

CREATE OR REPLACE FUNCTION app_private.fail_email_outbox_job(
    p_job_id UUID, p_worker_id UUID, p_error TEXT, p_retry_seconds INTEGER DEFAULT 60
)
RETURNS TEXT LANGUAGE plpgsql SECURITY DEFINER
SET search_path = pg_catalog, app_private, pg_temp
AS $fn$
DECLARE v_attempts INTEGER; v_status TEXT;
BEGIN
    IF NOT pg_catalog.pg_has_role(session_user, 'classroom_email_worker', 'member') THEN
        RAISE EXCEPTION 'Email worker role required.' USING ERRCODE = '42501';
    END IF;
    IF p_retry_seconds IS NULL OR p_retry_seconds NOT BETWEEN 5 AND 86400 THEN
        RAISE EXCEPTION 'Invalid retry interval.' USING ERRCODE = '22023';
    END IF;
    UPDATE app_private.email_outbox SET
        status = CASE WHEN attempts >= 8 THEN 'failed' ELSE 'pending' END,
        available_at = CASE WHEN attempts >= 8 THEN available_at
            ELSE clock_timestamp() + make_interval(secs => p_retry_seconds) END,
        encrypted_payload = CASE WHEN attempts >= 8 THEN NULL ELSE encrypted_payload END,
        lease_owner = NULL, lease_expires_at = NULL,
        last_error = left(COALESCE(NULLIF(btrim(p_error), ''), 'Email delivery failed'), 1000),
        updated_at = clock_timestamp()
     WHERE id = p_job_id AND status = 'processing' AND lease_owner = p_worker_id AND lease_expires_at > clock_timestamp()
     RETURNING status INTO v_status;
    RETURN COALESCE(v_status, 'not_owned');
END;
$fn$;

ALTER FUNCTION app_private.enqueue_email_outbox(JSONB) OWNER TO classroom_security_owner;
ALTER FUNCTION app_private.claim_email_outbox_jobs(UUID, INTEGER, INTEGER) OWNER TO classroom_security_owner;
ALTER FUNCTION app_private.complete_email_outbox_job(UUID, UUID) OWNER TO classroom_security_owner;
ALTER FUNCTION app_private.fail_email_outbox_job(UUID, UUID, TEXT, INTEGER) OWNER TO classroom_security_owner;

REVOKE ALL ON FUNCTION app_private.enqueue_email_outbox(JSONB) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.claim_email_outbox_jobs(UUID, INTEGER, INTEGER) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.complete_email_outbox_job(UUID, UUID) FROM PUBLIC;
REVOKE ALL ON FUNCTION app_private.fail_email_outbox_job(UUID, UUID, TEXT, INTEGER) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION app_private.enqueue_email_outbox(JSONB) TO classroom_app;
GRANT EXECUTE ON FUNCTION app_private.claim_email_outbox_jobs(UUID, INTEGER, INTEGER) TO classroom_email_worker;
GRANT EXECUTE ON FUNCTION app_private.complete_email_outbox_job(UUID, UUID) TO classroom_email_worker;
GRANT EXECUTE ON FUNCTION app_private.fail_email_outbox_job(UUID, UUID, TEXT, INTEGER) TO classroom_email_worker;

RESET ROLE;
REVOKE CREATE ON SCHEMA app_private FROM classroom_security_owner;
COMMIT;
