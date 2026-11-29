const { Pool } = require('pg');
const config = require('./env');

const workerPassword = process.env.EMAIL_WORKER_DB_PASSWORD;

if (!workerPassword) {
    throw new Error('EMAIL_WORKER_DB_PASSWORD is not configured');
}

const pool = new Pool({
    host: process.env.EMAIL_WORKER_DB_HOST || config.database.host,
    port: Number(process.env.EMAIL_WORKER_DB_PORT) || config.database.port,
    database: process.env.EMAIL_WORKER_DB_NAME || config.database.name,
    user: process.env.EMAIL_WORKER_DB_USER || 'classroom_email_worker_login',
    password: workerPassword,
    max: 1,
    idleTimeoutMillis: 30000,
    connectionTimeoutMillis: 5000,
    application_name: 'classconnect-email-worker'
});

pool.on('error', (error) => {
    console.error('Unexpected email worker database pool error:', error.message);
});

module.exports = pool;
