const withIdentityContext = require('../utils/withIdentityContext');

const createAcademicCourse = async (
    userId,
    universityId,
    courseData
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT app_private.create_academic_course(
                $1::uuid,
                $2::uuid,
                $3::text,
                $4::text,
                $5::text,
                $6::numeric
            ) AS course_id`,
            [
                universityId,
                courseData.departmentId ?? null,
                courseData.courseCode,
                courseData.title,
                courseData.description ?? null,
                courseData.creditHours ?? null
            ]
        );

        return { courseId: result.rows[0].course_id };
    });
};

const listAcademicCourses = async (
    userId,
    universityId,
    filters
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.list_academic_courses(
                $1::uuid,
                $2::uuid,
                $3::boolean
             )`,
            [
                universityId,
                filters.departmentId ?? null,
                filters.isActive ?? null
            ]
        );

        return result.rows;
    });
};

const getAcademicCourse = async (
    userId,
    universityId,
    courseId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.get_academic_course(
                $1::uuid,
                $2::uuid
             )`,
            [universityId, courseId]
        );

        return result.rows[0] || null;
    });
};

const updateAcademicCourse = async (
    userId,
    universityId,
    courseId,
    courseData
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        // Retrieve the existing course.
        const existingResult = await client.query(
            `SELECT *
             FROM app_private.get_academic_course(
                $1::uuid,
                $2::uuid
             )`,
            [universityId, courseId]
        );

        const existingCourse = existingResult.rows[0];

        if (!existingCourse) {
            return null;
        }

        // Preserve existing values for fields not supplied.
        const courseCode =
            courseData.courseCode ?? existingCourse.course_code;

        const title =
            courseData.title ?? existingCourse.title;

        const description =
            courseData.description !== undefined
                ? courseData.description
                : existingCourse.description;

        const creditHours =
            courseData.creditHours !== undefined
                ? courseData.creditHours
                : existingCourse.credit_hours;

        const result = await client.query(
            `SELECT app_private.update_academic_course(
                $1::uuid,
                $2::uuid,
                $3::text,
                $4::text,
                $5::text,
                $6::numeric
            ) AS course_id`,
            [
                universityId,
                courseId,
                courseCode,
                title,
                description,
                creditHours
            ]
        );

        return { courseId: result.rows[0].course_id };
    });
};

const deactivateAcademicCourse = async (
    userId,
    universityId,
    courseId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT app_private.deactivate_academic_course(
                $1::uuid,
                $2::uuid
            ) AS course_id`,
            [universityId, courseId]
        );

        return { courseId: result.rows[0].course_id };
    });
};

const reactivateAcademicCourse = async (
    userId,
    universityId,
    courseId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT app_private.reactivate_academic_course(
                $1::uuid,
                $2::uuid
            ) AS course_id`,
            [universityId, courseId]
        );

        return { courseId: result.rows[0].course_id };
    });
};

module.exports = {
    createAcademicCourse,
    listAcademicCourses,
    getAcademicCourse,
    updateAcademicCourse,
    deactivateAcademicCourse,
    reactivateAcademicCourse
};