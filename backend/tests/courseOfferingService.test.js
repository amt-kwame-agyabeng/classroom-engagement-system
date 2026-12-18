const test = require('node:test');
const assert = require('node:assert/strict');
const { mock } = require('node:test');
const { Pool } = require('pg');

const universityId = '22222222-2222-4222-8222-222222222222';
const userId = '11111111-1111-4111-8111-111111111111';
const academicCourseId = '33333333-3333-4333-8333-333333333333';
const academicPeriodId = '44444444-4444-4444-8444-444444444444';
const offeringId = '55555555-5555-4555-8555-555555555555';
const curriculumVersionId = '66666666-6666-4666-8666-666666666666';
const associationId = '77777777-7777-4777-8777-777777777777';

const offeringRecord = {
    id: offeringId,
    university_id: universityId,
    academic_course_id: academicCourseId,
    course_code: 'CSC401',
    course_title: 'Software Engineering',
    academic_period_id: academicPeriodId,
    offering_code: 'CSC401-2026',
    status: 'planned'
};

const associationRecord = {
    association_id: associationId,
    course_offering_id: offeringId,
    academic_course_id: academicCourseId,
    curriculum_version_id: curriculumVersionId
};

const createHarness = (queryHandler) => {
    const calls = [];

    const client = {
        query: async (sql, params) => {
            calls.push({ sql, params });
            return queryHandler(sql, params);
        },
        release: (error) => {
            calls.push({ released: true, error });
        }
    };

    const connectMock = mock.method(
        Pool.prototype,
        'connect',
        async () => client
    );

    const service = require('../src/services/courseOfferingService');

    return {
        service,
        calls,
        restore: () => connectMock.mock.restore()
    };
};

test('creates a course offering with the correct parameters', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('create_course_offering')) {
            return { rows: [{ course_offering_id: offeringId }] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.createCourseOffering(
            userId,
            universityId,
            {
                academicCourseId,
                academicPeriodId,
                offeringCode: 'CSC401-2026'
            }
        );

        assert.deepEqual(result, { offeringId });

        const functionCall = harness.calls.find((call) =>
            call.sql?.includes('create_course_offering')
        );

        assert.deepEqual(functionCall.params, [
            universityId,
            academicCourseId,
            academicPeriodId,
            'CSC401-2026'
        ]);

        assert.ok(harness.calls.some((call) => call.sql === 'BEGIN'));
        assert.ok(harness.calls.some((call) => call.sql === 'COMMIT'));
        assert.ok(harness.calls.some((call) => call.released));
    } finally {
        harness.restore();
    }
});

test('creates a course offering with a null offering code when omitted', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('create_course_offering')) {
            return { rows: [{ course_offering_id: offeringId }] };
        }

        return { rows: [] };
    });

    try {
        await harness.service.createCourseOffering(
            userId,
            universityId,
            { academicCourseId, academicPeriodId }
        );

        const functionCall = harness.calls.find((call) =>
            call.sql?.includes('create_course_offering')
        );

        assert.equal(functionCall.params[3], null);
    } finally {
        harness.restore();
    }
});

test('lists course offerings for the specified university', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('list_course_offerings')) {
            return { rows: [offeringRecord] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.listCourseOfferings(
            userId,
            universityId
        );

        assert.deepEqual(result, [offeringRecord]);

        const functionCall = harness.calls.find((call) =>
            call.sql?.includes('list_course_offerings')
        );

        assert.deepEqual(functionCall.params, [universityId]);
        assert.ok(harness.calls.some((call) => call.sql === 'COMMIT'));
    } finally {
        harness.restore();
    }
});

test('gets a course offering by university and offering IDs', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('get_course_offering')) {
            return { rows: [offeringRecord] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.getCourseOffering(
            userId,
            universityId,
            offeringId
        );

        assert.deepEqual(result, offeringRecord);

        const functionCall = harness.calls.find((call) =>
            call.sql?.includes('get_course_offering')
        );

        assert.deepEqual(functionCall.params, [universityId, offeringId]);
    } finally {
        harness.restore();
    }
});

test('returns null when a course offering does not exist', async () => {
    const harness = createHarness(() => ({ rows: [] }));

    try {
        const result = await harness.service.getCourseOffering(
            userId,
            universityId,
            offeringId
        );

        assert.equal(result, null);
        assert.ok(harness.calls.some((call) => call.sql === 'COMMIT'));
    } finally {
        harness.restore();
    }
});

test('updates a course offering while preserving omitted fields', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('get_course_offering')) {
            return { rows: [offeringRecord] };
        }

        if (sql.includes('update_course_offering')) {
            return { rows: [{ course_offering_id: offeringId }] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.updateCourseOffering(
            userId,
            universityId,
            offeringId,
            { status: 'active' }
        );

        assert.deepEqual(result, { offeringId });

        const updateCall = harness.calls.find((call) =>
            call.sql?.includes('update_course_offering')
        );

        assert.deepEqual(updateCall.params, [
            universityId,
            offeringId,
            offeringRecord.offering_code,
            'active'
        ]);
    } finally {
        harness.restore();
    }
});

test('allows an offering code to be explicitly cleared', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('get_course_offering')) {
            return { rows: [offeringRecord] };
        }

        if (sql.includes('update_course_offering')) {
            return { rows: [{ course_offering_id: offeringId }] };
        }

        return { rows: [] };
    });

    try {
        await harness.service.updateCourseOffering(
            userId,
            universityId,
            offeringId,
            { offeringCode: null }
        );

        const updateCall = harness.calls.find((call) =>
            call.sql?.includes('update_course_offering')
        );

        assert.equal(updateCall.params[2], null);
        assert.equal(updateCall.params[3], offeringRecord.status);
    } finally {
        harness.restore();
    }
});

test('returns null when attempting to update a missing course offering', async () => {
    const harness = createHarness(() => ({ rows: [] }));

    try {
        const result = await harness.service.updateCourseOffering(
            userId,
            universityId,
            offeringId,
            { status: 'active' }
        );

        assert.equal(result, null);

        assert.equal(
            harness.calls.some((call) =>
                call.sql?.includes('update_course_offering')
            ),
            false
        );
    } finally {
        harness.restore();
    }
});

test('adds a curriculum programme association', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('add_offering_programme')) {
            return { rows: [{ association_id: associationId }] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.addOfferingProgramme(
            userId,
            universityId,
            offeringId,
            curriculumVersionId
        );

        assert.deepEqual(result, { associationId });

        const functionCall = harness.calls.find((call) =>
            call.sql?.includes('add_offering_programme')
        );

        assert.deepEqual(functionCall.params, [
            universityId,
            offeringId,
            curriculumVersionId
        ]);
    } finally {
        harness.restore();
    }
});

test('lists curriculum programme associations for an offering', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('list_offering_programmes')) {
            return { rows: [associationRecord] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.listOfferingProgrammes(
            userId,
            universityId,
            offeringId
        );

        assert.deepEqual(result, [associationRecord]);

        const functionCall = harness.calls.find((call) =>
            call.sql?.includes('list_offering_programmes')
        );

        assert.deepEqual(functionCall.params, [
            universityId,
            offeringId
        ]);
    } finally {
        harness.restore();
    }
});

test('removes a curriculum association after confirming it belongs to the offering', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('list_offering_programmes')) {
            return { rows: [{ association_id: associationId }] };
        }

        if (sql.includes('remove_offering_programme')) {
            return { rows: [{ association_id: associationId }] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.removeOfferingProgramme(
            userId,
            universityId,
            offeringId,
            associationId
        );

        assert.deepEqual(result, { associationId });

        const lookupCall = harness.calls.find((call) =>
            call.sql?.includes('list_offering_programmes')
        );

        assert.deepEqual(lookupCall.params, [
            universityId,
            offeringId,
            associationId
        ]);

        const removalCall = harness.calls.find((call) =>
            call.sql?.includes('remove_offering_programme')
        );

        assert.deepEqual(removalCall.params, [
            universityId,
            associationId
        ]);
    } finally {
        harness.restore();
    }
});

test('returns null and skips removal when the association is not under the offering', async () => {
    const harness = createHarness(() => ({ rows: [] }));

    try {
        const result = await harness.service.removeOfferingProgramme(
            userId,
            universityId,
            offeringId,
            associationId
        );

        assert.equal(result, null);

        assert.equal(
            harness.calls.some((call) =>
                call.sql?.includes('remove_offering_programme')
            ),
            false
        );
    } finally {
        harness.restore();
    }
});

test('rolls back and releases the connection when a database operation fails', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('list_course_offerings')) {
            throw new Error('Simulated database failure');
        }

        return { rows: [] };
    });

    try {
        await assert.rejects(
            harness.service.listCourseOfferings(userId, universityId),
            /Simulated database failure/
        );

        assert.ok(harness.calls.some((call) => call.sql === 'ROLLBACK'));
        assert.ok(harness.calls.some((call) => call.released));
        assert.equal(
            harness.calls.some((call) => call.sql === 'COMMIT'),
            false
        );
    } finally {
        harness.restore();
    }
});
