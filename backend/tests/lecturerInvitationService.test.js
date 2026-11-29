
const test = require('node:test');
const assert = require('node:assert/strict');

const {
    createLecturerInvitationService
} = require('../src/services/lecturerInvitationService');

const invitationInput = {
    userId: '11111111-1111-4111-8111-111111111111',
    universityId: '22222222-2222-4222-8222-222222222222',
    email: 'lecturer@example.com',
    staffId: 'STAFF-001',
    departmentId: '33333333-3333-4333-8333-333333333333'
};

const invitationRecord = {
    invitation_id: '44444444-4444-4444-8444-444444444444',
    recipient_email: 'lecturer@example.com',
    invitation_token: 'test-secure-token',
    university_name: 'Example University',
    invitation_expires_at: '2026-12-04T12:00:00.000Z'
};

const createMockClient = ({
    invitationResponse = { rows: [invitationRecord] },
    outboxResponse = { rows: [{ job_id: 'email-job-123' }] }
} = {}) => {
    const calls = [];

    return {
        calls,
        query: async (sql, params) => {
            calls.push({ sql, params });

            if (sql.includes('create_lecturer_invitation')) {
                return invitationResponse;
            }

            if (sql.includes('enqueue_email_outbox')) {
                return outboxResponse;
            }

            throw new Error('Unexpected database query');
        }
    };
};

const createHarness = ({
    client = createMockClient(),
    encrypt = (value) => ({
        version: 1,
        iv: 'a'.repeat(24),
        authTag: 'b'.repeat(32),
        ciphertext: Buffer.from(value).toString('base64')
    })
} = {}) => {
    const transactions = [];

    const withIdentityContext = async (identity, callback) => {
        transactions.push(identity);
        return callback(client);
    };

    const service = createLecturerInvitationService({
        withIdentityContext,
        encrypt
    });

    return {
        service,
        client,
        transactions
    };
};

test('rejects a missing invitation URL before starting a transaction', async () => {
    const previousUrl = process.env.LECTURER_INVITATION_URL;
    delete process.env.LECTURER_INVITATION_URL;

    const { service, transactions } = createHarness();

    try {
        await assert.rejects(
            service.createLecturerInvitation(invitationInput),
            /LECTURER_INVITATION_URL is not configured/
        );

        assert.equal(transactions.length, 0);
    } finally {
        if (previousUrl === undefined) {
            delete process.env.LECTURER_INVITATION_URL;
        } else {
            process.env.LECTURER_INVITATION_URL = previousUrl;
        }
    }
});

test('rejects an invalid invitation URL before starting a transaction', async () => {
    const previousUrl = process.env.LECTURER_INVITATION_URL;
    process.env.LECTURER_INVITATION_URL = 'not-a-valid-url';

    const { service, transactions } = createHarness();

    try {
        await assert.rejects(
            service.createLecturerInvitation(invitationInput),
            /LECTURER_INVITATION_URL is invalid/
        );

        assert.equal(transactions.length, 0);
    } finally {
        if (previousUrl === undefined) {
            delete process.env.LECTURER_INVITATION_URL;
        } else {
            process.env.LECTURER_INVITATION_URL = previousUrl;
        }
    }
});

test('creates an invitation and queues its encrypted email in one transaction', async () => {
    const previousUrl = process.env.LECTURER_INVITATION_URL;
    process.env.LECTURER_INVITATION_URL =
        'https://example.test/accept-invitation';

    const { service, client, transactions } = createHarness();

    try {
        const result = await service.createLecturerInvitation(invitationInput);

        assert.deepEqual(result, {
            invitationId: invitationRecord.invitation_id,
            recipientEmail: invitationRecord.recipient_email,
            universityName: invitationRecord.university_name,
            expiresAt: invitationRecord.invitation_expires_at,
            emailQueued: true
        });

        assert.deepEqual(transactions, [{
            userId: invitationInput.userId,
            universityId: invitationInput.universityId
        }]);

        assert.equal(client.calls.length, 2);
        assert.match(client.calls[0].sql, /create_lecturer_invitation/);
        assert.match(client.calls[1].sql, /enqueue_email_outbox/);

        const encryptedPayload = JSON.parse(client.calls[1].params[0]);

        assert.equal(encryptedPayload.version, 1);
        assert.ok(encryptedPayload.iv);
        assert.ok(encryptedPayload.authTag);
        assert.ok(encryptedPayload.ciphertext);

        const decryptedTestPayload = JSON.parse(
            Buffer.from(encryptedPayload.ciphertext, 'base64').toString()
        );

        assert.equal(decryptedTestPayload.to, invitationInput.email);
        assert.match(
            decryptedTestPayload.textContent,
            /https:\/\/example\.test\/accept-invitation\?token=test-secure-token/
        );
        assert.match(
            decryptedTestPayload.htmlContent,
            /Example University/
        );
    } finally {
        if (previousUrl === undefined) {
            delete process.env.LECTURER_INVITATION_URL;
        } else {
            process.env.LECTURER_INVITATION_URL = previousUrl;
        }
    }
});

test('rejects the operation when the email cannot be queued', async () => {
    const previousUrl = process.env.LECTURER_INVITATION_URL;
    process.env.LECTURER_INVITATION_URL =
        'https://example.test/accept-invitation';

    const client = createMockClient({
        outboxResponse: { rows: [] }
    });

    const { service, transactions } = createHarness({ client });

    try {
        await assert.rejects(
            service.createLecturerInvitation(invitationInput),
            /Invitation email could not be queued/
        );

        assert.equal(transactions.length, 1);
        assert.equal(client.calls.length, 2);
    } finally {
        if (previousUrl === undefined) {
            delete process.env.LECTURER_INVITATION_URL;
        } else {
            process.env.LECTURER_INVITATION_URL = previousUrl;
        }
    }
});

test('rejects a URL containing credentials', async () => {
    const previousUrl = process.env.LECTURER_INVITATION_URL;
    process.env.LECTURER_INVITATION_URL =
        'https://user:password@example.test/invite';

    const { service, transactions } = createHarness();

    try {
        await assert.rejects(
            service.createLecturerInvitation(invitationInput),
            /cannot contain credentials/
        );

        assert.equal(transactions.length, 0);
    } finally {
        if (previousUrl === undefined) {
            delete process.env.LECTURER_INVITATION_URL;
        } else {
            process.env.LECTURER_INVITATION_URL = previousUrl;
        }
    }
});


const acceptanceInput = {
    userId: '55555555-5555-4555-8555-555555555555',
    token: 'a'.repeat(64)
};

const acceptedInvitationRecord = {
    invitation_id: '66666666-6666-4666-8666-666666666666',
    university_id: '22222222-2222-4222-8222-222222222222',
    university_name: 'Example University',
    staff_id: 'STAFF-001',
    department_id: '33333333-3333-4333-8333-333333333333',
    accepted_at: '2026-11-28T00:00:00.000Z'
};

test('accepts an invitation using account-level identity context', async () => {
    const calls = [];

    const client = {
        query: async (sql, params) => {
            calls.push({ sql, params });
            return { rows: [acceptedInvitationRecord] };
        }
    };

    const { service, transactions } = createHarness({ client });

    const result = await service.acceptLecturerInvitation(acceptanceInput);

    assert.deepEqual(result, {
        invitationId: acceptedInvitationRecord.invitation_id,
        universityId: acceptedInvitationRecord.university_id,
        universityName: acceptedInvitationRecord.university_name,
        staffId: acceptedInvitationRecord.staff_id,
        departmentId: acceptedInvitationRecord.department_id,
        acceptedAt: acceptedInvitationRecord.accepted_at
    });

    assert.deepEqual(transactions, [{
        userId: acceptanceInput.userId,
        universityId: null
    }]);

    assert.equal(calls.length, 1);
    assert.match(calls[0].sql, /app_private\.accept_lecturer_invitation/);
    assert.deepEqual(calls[0].params, [acceptanceInput.token]);
});

test('propagates database errors during invitation acceptance', async () => {
    const client = {
        query: async () => {
            throw new Error('Invitation token is invalid or expired');
        }
    };

    const { service, transactions } = createHarness({ client });

    await assert.rejects(
        service.acceptLecturerInvitation(acceptanceInput),
        /Invitation token is invalid or expired/
    );

    assert.deepEqual(transactions, [{
        userId: acceptanceInput.userId,
        universityId: null
    }]);
});
