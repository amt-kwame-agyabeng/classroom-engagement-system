const pool = require('../config/emailWorkerDatabase');
const { decrypt } = require('../utils/emailEncryption');
const { sendEmail } = require('../services/emailService');
const { createEmailOutboxWorker } = require('./emailOutboxWorker');

const worker = createEmailOutboxWorker({
    pool,
    decrypt,
    sendEmail,
    pollIntervalMs: 5000,
    leaseSeconds: 180
});

let shuttingDown = false;

const shutdown = async (signal) => {
    if (shuttingDown) return;

    shuttingDown = true;
    console.log(`Email worker received ${signal}; shutting down...`);

    worker.stop();

    try {
        await worker.startPromise;
        await pool.end();
        console.log('Email worker database connection closed');
        process.exitCode = 0;
    } catch (error) {
        console.error('Email worker shutdown failed:', error.message);
        process.exitCode = 1;
    }
};

process.once('SIGINT', () => shutdown('SIGINT'));
process.once('SIGTERM', () => shutdown('SIGTERM'));

worker.startPromise = worker.start()
    .catch(async (error) => {
        console.error('Email worker stopped unexpectedly:', error.message);
        process.exitCode = 1;
    })
    .finally(async () => {
        if (!shuttingDown) {
            await pool.end();
        }
    });
