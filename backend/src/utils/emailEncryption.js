const crypto = require('crypto');
const config = require('../config/env');

const ALGORITHM = 'aes-256-gcm';
const IV_LENGTH = 12;

const getKey = () => Buffer.from(config.email.encryptionKey, 'hex');

const encrypt = (plaintext) => {
    if (typeof plaintext !== 'string' || plaintext.length === 0) {
        throw new TypeError('Plaintext must be a non-empty string');
    }

    const iv = crypto.randomBytes(IV_LENGTH);
    const cipher = crypto.createCipheriv(ALGORITHM, getKey(), iv);

    const ciphertext = Buffer.concat([
        cipher.update(plaintext, 'utf8'),
        cipher.final()
    ]);

    return {
        version: 1,
        iv: iv.toString('hex'),
        authTag: cipher.getAuthTag().toString('hex'),
        ciphertext: ciphertext.toString('hex')
    };
};

const decrypt = (payload) => {
    if (
        !payload ||
        payload.version !== 1 ||
        typeof payload.iv !== 'string' ||
        !/^[0-9a-f]{24}$/i.test(payload.iv) ||
        typeof payload.authTag !== 'string' ||
        !/^[0-9a-f]{32}$/i.test(payload.authTag) ||
        typeof payload.ciphertext !== 'string' ||
        !/^(?:[0-9a-f]{2})+$/i.test(payload.ciphertext)
    ) {
        throw new Error('Invalid encrypted email payload');
    }

    const decipher = crypto.createDecipheriv(
        ALGORITHM,
        getKey(),
        Buffer.from(payload.iv, 'hex')
    );

    decipher.setAuthTag(Buffer.from(payload.authTag, 'hex'));

    const plaintext = Buffer.concat([
        decipher.update(Buffer.from(payload.ciphertext, 'hex')),
        decipher.final()
    ]);

    return plaintext.toString('utf8');
};

module.exports = { encrypt, decrypt };
