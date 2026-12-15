const withIdentityContext = require('../utils/withIdentityContext');

const createAcademicPeriod = async (
    userId,
    universityId,
    academicPeriodData
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT app_private.create_academic_period(
                $1::uuid,
                $2::uuid,
                $3::uuid,
                $4::date,
                $5::date,
                $6::text
            ) AS academic_period_id`,
            [
                universityId,
                academicPeriodData.academicYearId,
                academicPeriodData.academicSemesterId,
                academicPeriodData.startDate,
                academicPeriodData.endDate,
                academicPeriodData.status
            ]
        );

        return { academicPeriodId: result.rows[0].academic_period_id };
    });
};

const listAcademicPeriods = async (userId, universityId) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.list_academic_periods($1::uuid)`,
            [universityId]
        );

        return result.rows;
    });
};

const getAcademicPeriod = async (
    userId,
    universityId,
    academicPeriodId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.get_academic_period(
                $1::uuid,
                $2::uuid
             )`,
            [universityId, academicPeriodId]
        );

        return result.rows[0] || null;
    });
};

const updateAcademicPeriod = async (
    userId,
    universityId,
    academicPeriodId,
    academicPeriodData
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const existingResult = await client.query(
            `SELECT *
             FROM app_private.get_academic_period(
                $1::uuid,
                $2::uuid
             )`,
            [universityId, academicPeriodId]
        );

        const existingAcademicPeriod = existingResult.rows[0];

        if (!existingAcademicPeriod) {
            return null;
        }

        const academicYearId =
            academicPeriodData.academicYearId ??
            existingAcademicPeriod.academic_year_id;

        const academicSemesterId =
            academicPeriodData.academicSemesterId ??
            existingAcademicPeriod.academic_semester_id;

        const startDate =
            academicPeriodData.startDate ??
            existingAcademicPeriod.start_date;

        const endDate =
            academicPeriodData.endDate ??
            existingAcademicPeriod.end_date;

        const status =
            academicPeriodData.status ??
            existingAcademicPeriod.status;

        const result = await client.query(
            `SELECT app_private.update_academic_period(
                $1::uuid,
                $2::uuid,
                $3::uuid,
                $4::uuid,
                $5::date,
                $6::date,
                $7::text
            ) AS academic_period_id`,
            [
                universityId,
                academicPeriodId,
                academicYearId,
                academicSemesterId,
                startDate,
                endDate,
                status
            ]
        );

        return { academicPeriodId: result.rows[0].academic_period_id };
    });
};

module.exports = {
    createAcademicPeriod,
    listAcademicPeriods,
    getAcademicPeriod,
    updateAcademicPeriod
};
