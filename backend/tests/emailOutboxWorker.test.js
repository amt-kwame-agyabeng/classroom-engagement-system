const test = require('node:test');
const assert = require('node:assert/strict');

const {
    createEmailOutboxWorker,
    validateEmailPayload
} = require('../src/workers/emailOutboxWorker');

const validPayload = {
    to: 'lecturer@example.com',
    subject: 'Lecturer invitation',
    htmlContent: '<p>You have been invited.</p>',
    textContent: 'You have been invited.'
};

const encryptedPayload = {
    version: 1,
    iv: 'a'.repeat(24),
    authTag: 'b'.repeat(32),
    ciphertext: 'c'.repeat(32)
};

const createMockPool = (responses) => {
    const calls = [];

    return {
        calls,
        query: async (sql, params) => {
            calls.push({ sql, params });
            const response = responses.shift();

            if (response instanceof Error) throw response;
            return response;
        }
    };
};

const logger = {
    info() {},
    warn() {},
    error() {}
};

test('validates a complete email payload', () => {
    assert.deepEqual(validateEmailPayload(validPayload), validPayload);
});

test('rejects an invalid email recipient', () => {
    assert.throws(
        () => validateEmailPayload({ ...validPayload, to: 'not-an-email' }),
        /Invalid email content/
    );
});

test('rejects missing email content', () => {
    assert.throws(
        () => validateEmailPayload({ ...validPayload, subject: '' }),
        /Invalid email content/
    );
});

test('returns false when no job is available', async () => {
    const pool = createMockPool([{ rows: [] }]);

    const worker = createEmailOutboxWorker({
        pool,
        decrypt: () => '',
        sendEmail: async () => {},
        logger
    });

    assert.equal(await worker.processNextJob(), false);
    assert.equal(pool.calls.length, 1);
});

test('delivers an email and completes its job', async () => {
    const pool = createMockPool([
        {
            rows: [{
                job_id: 'job-123',
                encrypted_payload: encryptedPayload,
                attempt_number: 1
            }]
        },
        { rows: [{ completed: true }] }
    ]);

    let deliveredPayload;

    const worker = createEmailOutboxWorker({
        pool,
        decrypt: () => JSON.stringify(validPayload),
        sendEmail: async (payload) => {
            deliveredPayload = payload;
        },
        workerId: 'worker-123',
        logger
    });

    assert.equal(await worker.processNextJob(), true);
    assert.deepEqual(deliveredPayload, validPayload);
    assert.equal(pool.calls.length, 2);
    assert.match(pool.calls[1].sql, /complete_email_outbox_job/);
});

test('records a delivery failure for retry', async () => {
    const pool = createMockPool([
        {
            rows: [{
                job_id: 'job-456',
                encrypted_payload: encryptedPayload,
                attempt_number: 1
            }]
        },
        { rows: [{ result: 'pending' }] }
    ]);

    const worker = createEmailOutboxWorker({
        pool,
        decrypt: () => {
            throw new Error('Decryption failed');
        },
        sendEmail: async () => {
            assert.fail('Email must not be sent after decryption failure');
        },
        workerId: 'worker-123',
        logger
    });

    assert.equal(await worker.processNextJob(), true);
    assert.equal(pool.calls.length, 2);
    assert.match(pool.calls[1].sql, /fail_email_outbox_job/);
    assert.equal(pool.calls[1].params[3], 60);
});

test('does not complete a job when Brevo delivery fails', async () => {
    const pool = createMockPool([
        {
            rows: [{
                job_id: 'job-789',
                encrypted_payload: encryptedPayload,
                attempt_number: 2
            }]
        },
        { rows: [{ result: 'pending' }] }
    ]);

    const worker = createEmailOutboxWorker({
        pool,
        decrypt: () => JSON.stringify(validPayload),
        sendEmail: async () => {
            throw new Error('Provider unavailable');
        },
        workerId: 'worker-123',
        logger
    });

    assert.equal(await worker.processNextJob(), true);
    assert.equal(pool.calls.length, 2);
    assert.match(pool.calls[1].sql, /fail_email_outbox_job/);
    assert.equal(pool.calls[1].params[3], 120);
});

test('does not report completion when the lease is no longer valid', async () => {
    const pool = createMockPool([
        {
            rows: [{
                job_id: 'job-999',
                encrypted_payload: encryptedPayload,
                attempt_number: 1
            }]
        },
        { rows: [{ completed: false }] }
    ]);

    const worker = createEmailOutboxWorker({
        pool,
        decrypt: () => JSON.stringify(validPayload),
        sendEmail: async () => {},
        workerId: 'worker-123',
        logger
    });

    assert.equal(await worker.processNextJob(), true);
    assert.equal(pool.calls.length, 2);
});
