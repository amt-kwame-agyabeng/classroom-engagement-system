const withIdentityContext = require('../utils/withIdentityContext');

const createAcademicYear = async (
    userId,
    universityId,
    academicYearData
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT app_private.create_academic_year(
                $1::uuid,
                $2::text,
                $3::date,
                $4::date,
                $5::boolean
            ) AS academic_year_id`,
            [
                universityId,
                academicYearData.name,
                academicYearData.startDate,
                academicYearData.endDate,
                academicYearData.isCurrent
            ]
        );

        return { academicYearId: result.rows[0].academic_year_id };
    });
};

const listAcademicYears = async (userId, universityId) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.list_academic_years($1::uuid)`,
            [universityId]
        );

        return result.rows;
    });
};

const getAcademicYear = async (
    userId,
    universityId,
    academicYearId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.get_academic_year(
                $1::uuid,
                $2::uuid
             )`,
            [universityId, academicYearId]
        );

        return result.rows[0] || null;
    });
};

const updateAcademicYear = async (
    userId,
    universityId,
    academicYearId,
    academicYearData
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const existingResult = await client.query(
            `SELECT *
             FROM app_private.get_academic_year(
                $1::uuid,
                $2::uuid
             )`,
            [universityId, academicYearId]
        );

        const existingAcademicYear = existingResult.rows[0];

        if (!existingAcademicYear) {
            return null;
        }

        const name =
            academicYearData.name ?? existingAcademicYear.name;

        const startDate =
            academicYearData.startDate ?? existingAcademicYear.start_date;

        const endDate =
            academicYearData.endDate ?? existingAcademicYear.end_date;

        const isCurrent =
            academicYearData.isCurrent ?? existingAcademicYear.is_current;

        const result = await client.query(
            `SELECT app_private.update_academic_year(
                $1::uuid,
                $2::uuid,
                $3::text,
                $4::date,
                $5::date,
                $6::boolean
            ) AS academic_year_id`,
            [
                universityId,
                academicYearId,
                name,
                startDate,
                endDate,
                isCurrent
            ]
        );

        return { academicYearId: result.rows[0].academic_year_id };
    });
};

module.exports = {
    createAcademicYear,
    listAcademicYears,
    getAcademicYear,
    updateAcademicYear
};
