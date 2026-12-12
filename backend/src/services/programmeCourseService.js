const withIdentityContext = require('../utils/withIdentityContext');

const addProgrammeCourse = async (
    userId,
    universityId,
    programmeId,
    curriculumVersionId,
    data
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT app_private.add_programme_course(
                $1::uuid, $2::uuid, $3::uuid, $4::uuid,
                $5::uuid, $6::smallint, $7::boolean
            ) AS programme_course_id`,
            [
                universityId,
                programmeId,
                curriculumVersionId,
                data.academicCourseId,
                data.academicSemesterId,
                data.studyLevel,
                data.isCompulsory
            ]
        );

        return { programmeCourseId: result.rows[0].programme_course_id };
    });
};

const listProgrammeCourses = async (
    userId,
    universityId,
    programmeId,
    curriculumVersionId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT * FROM app_private.list_programme_courses(
                $1::uuid, $2::uuid, $3::uuid
            )`,
            [universityId, programmeId, curriculumVersionId]
        );

        return result.rows;
    });
};

const getProgrammeCourse = async (
    userId,
    universityId,
    programmeId,
    curriculumVersionId,
    programmeCourseId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT * FROM app_private.get_programme_course(
                $1::uuid, $2::uuid, $3::uuid, $4::uuid
            )`,
            [universityId, programmeId, curriculumVersionId, programmeCourseId]
        );

        return result.rows[0] || null;
    });
};

const updateProgrammeCourse = async (
    userId,
    universityId,
    programmeId,
    curriculumVersionId,
    programmeCourseId,
    data
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const existingResult = await client.query(
            `SELECT * FROM app_private.get_programme_course(
                $1::uuid, $2::uuid, $3::uuid, $4::uuid
            )`,
            [universityId, programmeId, curriculumVersionId, programmeCourseId]
        );

        const existing = existingResult.rows[0];

        if (!existing) {
            return null;
        }

        const academicSemesterId =
            data.academicSemesterId ?? existing.academic_semester_id;

        const studyLevel =
            data.studyLevel ?? existing.study_level;

        const isCompulsory =
            data.isCompulsory ?? existing.is_compulsory;

        const result = await client.query(
            `SELECT app_private.update_programme_course(
                $1::uuid, $2::uuid, $3::uuid, $4::uuid,
                $5::uuid, $6::smallint, $7::boolean
            ) AS programme_course_id`,
            [
                universityId,
                programmeId,
                curriculumVersionId,
                programmeCourseId,
                academicSemesterId,
                studyLevel,
                isCompulsory
            ]
        );

        return { programmeCourseId: result.rows[0].programme_course_id };
    });
};

const removeProgrammeCourse = async (
    userId,
    universityId,
    programmeId,
    curriculumVersionId,
    programmeCourseId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT app_private.remove_programme_course(
                $1::uuid, $2::uuid, $3::uuid, $4::uuid
            ) AS programme_course_id`,
            [universityId, programmeId, curriculumVersionId, programmeCourseId]
        );

        return { programmeCourseId: result.rows[0].programme_course_id };
    });
};

module.exports = {
    addProgrammeCourse,
    listProgrammeCourses,
    getProgrammeCourse,
    updateProgrammeCourse,
    removeProgrammeCourse
};