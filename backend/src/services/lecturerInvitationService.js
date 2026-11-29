
const defaultWithIdentityContext = require('../utils/withIdentityContext');
const defaultEmailEncryption = require('../utils/emailEncryption');

const escapeHtml = (value) =>
    String(value).replace(/[&<>"']/g, (character) => ({
        '&': '&amp;',
        '<': '&lt;',
        '>': '&gt;',
        '"': '&quot;',
        "'": '&#39;'
    })[character]);

const getInvitationUrlBase = () => {
    const configuredUrl = process.env.LECTURER_INVITATION_URL;

    if (!configuredUrl) {
        throw new Error('LECTURER_INVITATION_URL is not configured');
    }

    let invitationUrl;

    try {
        invitationUrl = new URL(configuredUrl);
    } catch {
        throw new Error('LECTURER_INVITATION_URL is invalid');
    }

    if (!['http:', 'https:'].includes(invitationUrl.protocol)) {
        throw new Error('LECTURER_INVITATION_URL must use HTTP or HTTPS');
    }

    if (invitationUrl.username || invitationUrl.password) {
        throw new Error('LECTURER_INVITATION_URL cannot contain credentials');
    }

    return invitationUrl;
};

const buildInvitationUrl = (baseUrl, token) => {
    const invitationUrl = new URL(baseUrl);
    invitationUrl.searchParams.set('token', token);
    return invitationUrl.toString();
};

const createLecturerInvitationService = ({
    withIdentityContext,
    encrypt
}) => {
    if (typeof withIdentityContext !== 'function') {
        throw new TypeError('withIdentityContext must be a function');
    }

    if (typeof encrypt !== 'function') {
        throw new TypeError('encrypt must be a function');
    }

    const createLecturerInvitation = async ({
        userId,
        universityId,
        email,
        staffId,
        departmentId = null
    }) => {
        const invitationUrlBase = getInvitationUrlBase();

        return withIdentityContext(
            { userId, universityId },
            async (client) => {
                const invitationResult = await client.query(
                    `SELECT *
                     FROM app_private.create_lecturer_invitation(
                         $1::uuid,
                         $2::text,
                         $3::varchar,
                         $4::uuid
                     )`,
                    [universityId, email, staffId, departmentId]
                );

                const invitation = invitationResult.rows[0];

                if (!invitation) {
                    throw new Error('Invitation creation returned no result');
                }

                const invitationUrl = buildInvitationUrl(
                    invitationUrlBase,
                    invitation.invitation_token
                );

                const safeUniversityName = escapeHtml(
                    invitation.university_name
                );

                const safeStaffId = escapeHtml(staffId);
                const safeInvitationUrl = escapeHtml(invitationUrl);

                const subject =
                    `Invitation to join ${invitation.university_name} as a lecturer on Class Connect`;

                const htmlContent = `
                    <div>
                        <h2>Lecturer Invitation</h2>
                        <p>
                            You have been invited to join
                            <strong>${safeUniversityName}</strong>
                            as a lecturer on Class Connect.
                        </p>
                        <p>Your staff ID is: <strong>${safeStaffId}</strong></p>
                        <p>
                            To continue, use the link below to register or sign in
                            and accept your invitation:
                        </p>
                        <p>
                            <a href="${safeInvitationUrl}">
                                Accept Lecturer Invitation
                            </a>
                        </p>
                        <p>This invitation expires in 7 days.</p>
                        <p>
                            If you were not expecting this invitation,
                            you can ignore this email.
                        </p>
                    </div>
                `;

                const textContent = [
                    'Lecturer Invitation',
                    '',
                    `You have been invited to join ${invitation.university_name} as a lecturer on Class Connect.`,
                    `Your staff ID is: ${staffId}`,
                    '',
                    'Register or sign in, then use this link to accept your invitation:',
                    invitationUrl,
                    '',
                    'This invitation expires in 7 days.',
                    'If you were not expecting this invitation, you can ignore this email.'
                ].join('\n');

                const encryptedPayload = encrypt(JSON.stringify({
                    to: invitation.recipient_email,
                    subject,
                    htmlContent,
                    textContent
                }));

                const outboxResult = await client.query(
                    `SELECT app_private.enqueue_email_outbox(
                        $1::jsonb
                    ) AS job_id`,
                    [JSON.stringify(encryptedPayload)]
                );

                if (!outboxResult.rows[0]?.job_id) {
                    throw new Error('Invitation email could not be queued');
                }

                return {
                    invitationId: invitation.invitation_id,
                    recipientEmail: invitation.recipient_email,
                    universityName: invitation.university_name,
                    expiresAt: invitation.invitation_expires_at,
                    emailQueued: true
                };
            }
        );
    };

    const acceptLecturerInvitation = async ({ userId, token }) => {
        return withIdentityContext(
            { userId, universityId: null },
            async (client) => {
                const result = await client.query(
                    `SELECT *
                     FROM app_private.accept_lecturer_invitation($1::text)`,
                    [token]
                );

                const invitation = result.rows[0];

                if (!invitation) {
                    throw new Error(
                        'Invitation acceptance returned no result'
                    );
                }

                return {
                    invitationId: invitation.invitation_id,
                    universityId: invitation.university_id,
                    universityName: invitation.university_name,
                    staffId: invitation.staff_id,
                    departmentId: invitation.department_id,
                    acceptedAt: invitation.accepted_at
                };
            }
        );
    };

    return {
        createLecturerInvitation,
        acceptLecturerInvitation
    };
};

const { createLecturerInvitation, acceptLecturerInvitation } = createLecturerInvitationService({
    withIdentityContext: defaultWithIdentityContext,
    encrypt: defaultEmailEncryption.encrypt
});

module.exports = {
    createLecturerInvitation,
    acceptLecturerInvitation,
    createLecturerInvitationService
};
