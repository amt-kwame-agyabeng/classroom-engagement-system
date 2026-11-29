const crypto = require('crypto');

const validateEmailPayload = (payload) => {
    if (
        !payload ||
        typeof payload !== 'object' ||
        Array.isArray(payload) ||
        typeof payload.to !== 'string' ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(payload.to) ||
        typeof payload.subject !== 'string' ||
        !payload.subject.trim() ||
        typeof payload.htmlContent !== 'string' ||
        !payload.htmlContent.trim() ||
        typeof payload.textContent !== 'string' ||
        !payload.textContent.trim()
    ) {
        throw new Error('Invalid email content');
    }

    return {
        to: payload.to,
        subject: payload.subject,
        htmlContent: payload.htmlContent,
        textContent: payload.textContent
    };
};

const createEmailOutboxWorker = ({
    pool,
    decrypt,
    sendEmail,
    workerId = crypto.randomUUID(),
    pollIntervalMs = 5000,
    leaseSeconds = 180,
    logger = console
}) => {
    if (!pool || typeof pool.query !== 'function') {
        throw new TypeError('A PostgreSQL pool is required');
    }

    if (typeof decrypt !== 'function' || typeof sendEmail !== 'function') {
        throw new TypeError('Decrypt and sendEmail functions are required');
    }

    let stopping = false;

    const sleep = (ms) =>
        new Promise((resolve) => setTimeout(resolve, ms));

    const processNextJob = async () => {
        const claimResult = await pool.query(
            `SELECT *
             FROM app_private.claim_email_outbox_jobs($1, $2, $3)`,
            [workerId, 1, leaseSeconds]
        );

        if (claimResult.rows.length === 0) {
            return false;
        }

        const job = claimResult.rows[0];

        try {
            const plaintext = decrypt(job.encrypted_payload);
            const payload = validateEmailPayload(JSON.parse(plaintext));

            await sendEmail(payload);
        } catch (error) {
            const retrySeconds = Math.min(
                3600,
                60 * (2 ** Math.max(0, job.attempt_number - 1))
            );

            const failureResult = await pool.query(
                `SELECT app_private.fail_email_outbox_job(
                    $1, $2, $3, $4
                ) AS result`,
                [
                    job.job_id,
                    workerId,
                    `Email processing failed on attempt ${job.attempt_number}`,
                    retrySeconds
                ]
            );

            logger.error(
                `Email job ${job.job_id} failed: ${failureResult.rows[0].result}`
            );

            return true;
        }

        // Keep completion outside the delivery catch block.
        // If completion fails after Brevo accepted the email,
        // the lease will eventually expire and the job may be retried.
        const completionResult = await pool.query(
            `SELECT app_private.complete_email_outbox_job(
                $1, $2
            ) AS completed`,
            [job.job_id, workerId]
        );

        if (!completionResult.rows[0].completed) {
            logger.warn(
                `Email job ${job.job_id} could not be completed because its lease is no longer valid`
            );
        } else {
            logger.info(`Email job ${job.job_id} delivered successfully`);
        }

        return true;
    };

    const start = async () => {
        logger.info(`Email worker started (${workerId})`);

        while (!stopping) {
            try {
                const processed = await processNextJob();

                if (!processed && !stopping) {
                    await sleep(pollIntervalMs);
                }
            } catch (error) {
                logger.error('Email worker processing error:', error.message);

                if (!stopping) {
                    await sleep(pollIntervalMs);
                }
            }
        }

        logger.info('Email worker stopped');
    };

    const stop = () => {
        stopping = true;
    };

    return { start, stop, processNextJob };
};

module.exports = {
    createEmailOutboxWorker,
    validateEmailPayload
};
