const withIdentityContext = require('../utils/withIdentityContext');

const createAcademicSemester = async (
    userId,
    universityId,
    semesterData
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT app_private.create_academic_semester(
                $1::uuid,
                $2::text,
                $3::smallint
            ) AS semester_id`,
            [
                universityId,
                semesterData.name,
                semesterData.semesterNumber
            ]
        );

        return { semesterId: result.rows[0].semester_id };
    });
};

const listAcademicSemesters = async (
    userId,
    universityId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.list_academic_semesters($1::uuid)`,
            [universityId]
        );

        return result.rows;
    });
};

const getAcademicSemester = async (
    userId,
    universityId,
    semesterId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.get_academic_semester(
                $1::uuid,
                $2::uuid
             )`,
            [universityId, semesterId]
        );

        return result.rows[0] || null;
    });
};

const updateAcademicSemester = async (
    userId,
    universityId,
    semesterId,
    semesterData
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const existingResult = await client.query(
            `SELECT *
             FROM app_private.get_academic_semester(
                $1::uuid,
                $2::uuid
             )`,
            [universityId, semesterId]
        );

        const existingSemester = existingResult.rows[0];

        if (!existingSemester) {
            return null;
        }

        const name =
            semesterData.name ?? existingSemester.name;

        const semesterNumber =
            semesterData.semesterNumber ?? existingSemester.semester_number;

        const result = await client.query(
            `SELECT app_private.update_academic_semester(
                $1::uuid,
                $2::uuid,
                $3::text,
                $4::smallint
            ) AS semester_id`,
            [
                universityId,
                semesterId,
                name,
                semesterNumber
            ]
        );

        return { semesterId: result.rows[0].semester_id };
    });
};

module.exports = {
    createAcademicSemester,
    listAcademicSemesters,
    getAcademicSemester,
    updateAcademicSemester
};
