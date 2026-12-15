const test = require('node:test');
const assert = require('node:assert/strict');
const { mock } = require('node:test');
const { Pool } = require('pg');

const universityId = '22222222-2222-4222-8222-222222222222';
const userId = '11111111-1111-4111-8111-111111111111';
const academicYearId = '33333333-3333-4333-8333-333333333333';
const academicSemesterId = '44444444-4444-4444-8444-444444444444';
const academicPeriodId = '55555555-5555-4555-8555-555555555555';

const academicPeriodRecord = {
    id: academicPeriodId,
    university_id: universityId,
    academic_year_id: academicYearId,
    academic_year_name: '2026/2027',
    academic_semester_id: academicSemesterId,
    academic_semester_name: 'First Semester',
    start_date: '2026-09-01',
    end_date: '2026-12-20',
    status: 'upcoming',
    created_at: '2026-08-01T10:00:00.000Z'
};

const createHarness = (queryHandler) => {
    const calls = [];
    const client = {
        query: async (sql, params) => {
            calls.push({ sql, params });
            return queryHandler(sql, params);
        },
        release: () => {
            calls.push({ released: true });
        }
    };

    const connectMock = mock.method(
        Pool.prototype,
        'connect',
        async () => client
    );

    const service = require('../src/services/academicPeriodService');

    return {
        service,
        calls,
        client,
        restore: () => {
            connectMock.mock.restore();
        }
    };
};

test('creates an academic period using the correct database function and parameters', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('create_academic_period')) {
            return { rows: [{ academic_period_id: academicPeriodId }] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.createAcademicPeriod(
            userId,
            universityId,
            {
                academicYearId,
                academicSemesterId,
                startDate: '2026-09-01',
                endDate: '2026-12-20',
                status: 'upcoming'
            }
        );

        assert.deepEqual(result, {
            academicPeriodId
        });

        const functionCall = harness.calls.find((call) =>
            call.sql?.includes('create_academic_period')
        );

        assert.ok(functionCall);
        assert.deepEqual(functionCall.params, [
            universityId,
            academicYearId,
            academicSemesterId,
            '2026-09-01',
            '2026-12-20',
            'upcoming'
        ]);

        assert.ok(harness.calls.some((call) => call.sql === 'BEGIN'));
        assert.ok(harness.calls.some((call) => call.sql === 'COMMIT'));
        assert.ok(harness.calls.some((call) => call.released));
    } finally {
        harness.restore();
    }
});

test('lists academic periods for the specified university', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('list_academic_periods')) {
            return { rows: [academicPeriodRecord] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.listAcademicPeriods(
            userId,
            universityId
        );

        assert.deepEqual(result, [academicPeriodRecord]);

        const functionCall = harness.calls.find((call) =>
            call.sql?.includes('list_academic_periods')
        );

        assert.deepEqual(functionCall.params, [universityId]);
        assert.ok(harness.calls.some((call) => call.sql === 'COMMIT'));
    } finally {
        harness.restore();
    }
});

test('gets an academic period by university and period IDs', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('get_academic_period')) {
            return { rows: [academicPeriodRecord] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.getAcademicPeriod(
            userId,
            universityId,
            academicPeriodId
        );

        assert.deepEqual(result, academicPeriodRecord);

        const functionCall = harness.calls.find((call) =>
            call.sql?.includes('get_academic_period')
        );

        assert.deepEqual(functionCall.params, [
            universityId,
            academicPeriodId
        ]);
    } finally {
        harness.restore();
    }
});

test('returns null when an academic period does not exist', async () => {
    const harness = createHarness(() => ({ rows: [] }));

    try {
        const result = await harness.service.getAcademicPeriod(
            userId,
            universityId,
            academicPeriodId
        );

        assert.equal(result, null);
        assert.ok(harness.calls.some((call) => call.sql === 'COMMIT'));
    } finally {
        harness.restore();
    }
});

test('updates an academic period while preserving omitted fields', async () => {
    const updatedPeriodId = academicPeriodId;

    const harness = createHarness((sql) => {
        if (sql.includes('get_academic_period')) {
            return { rows: [academicPeriodRecord] };
        }

        if (sql.includes('update_academic_period')) {
            return { rows: [{ academic_period_id: updatedPeriodId }] };
        }

        return { rows: [] };
    });

    try {
        const result = await harness.service.updateAcademicPeriod(
            userId,
            universityId,
            academicPeriodId,
            {
                status: 'active'
            }
        );

        assert.deepEqual(result, {
            academicPeriodId: updatedPeriodId
        });

        const updateCall = harness.calls.find((call) =>
            call.sql?.includes('update_academic_period')
        );

        assert.deepEqual(updateCall.params, [
            universityId,
            academicPeriodId,
            academicYearId,
            academicSemesterId,
            '2026-09-01',
            '2026-12-20',
            'active'
        ]);
    } finally {
        harness.restore();
    }
});

test('returns null when attempting to update a missing academic period', async () => {
    const harness = createHarness(() => ({ rows: [] }));

    try {
        const result = await harness.service.updateAcademicPeriod(
            userId,
            universityId,
            academicPeriodId,
            {
                status: 'active'
            }
        );

        assert.equal(result, null);

        assert.equal(
            harness.calls.some((call) =>
                call.sql?.includes('update_academic_period')
            ),
            false
        );
    } finally {
        harness.restore();
    }
});

test('rolls back and releases the connection when a database operation fails', async () => {
    const harness = createHarness((sql) => {
        if (sql.includes('list_academic_periods')) {
            throw new Error('Simulated database failure');
        }

        return { rows: [] };
    });

    try {
        await assert.rejects(
            harness.service.listAcademicPeriods(userId, universityId),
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
