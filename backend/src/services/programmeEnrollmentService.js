
const withIdentityContext = require('../utils/withIdentityContext');

// Create a programme enrolment.
const createProgrammeEnrollment = async (
    userId,
    universityId,
    {
        studentUserId,
        programmeId,
        curriculumVersionId
    }
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.create_programme_enrollment(
                    $1::uuid,
                    $2::uuid,
                    $3::uuid,
                    $4::uuid
                ) AS enrollment_id`,
                [
                    universityId,
                    studentUserId,
                    programmeId,
                    curriculumVersionId
                ]
            );

            return {
                enrollmentId: result.rows[0].enrollment_id
            };
        }
    );
};

// List programme enrolments, optionally filtered by status.
const listProgrammeEnrollments = async (
    userId,
    universityId,
    { status = null } = {}
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.list_programme_enrollments(
                    $1::uuid,
                    $2::text
                 )`,
                [universityId, status]
            );

            return result.rows;
        }
    );
};

// Retrieve one programme enrolment.
const getProgrammeEnrollment = async (
    userId,
    universityId,
    enrollmentId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.get_programme_enrollment(
                    $1::uuid,
                    $2::uuid
                 )`,
                [universityId, enrollmentId]
            );

            return result.rows[0] || null;
        }
    );
};

// Update a programme enrolment's status.
const updateProgrammeEnrollmentStatus = async (
    userId,
    universityId,
    enrollmentId,
    { status, reason = null }
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.update_programme_enrollment_status(
                    $1::uuid,
                    $2::uuid,
                    $3::text,
                    $4::text
                ) AS enrollment_id`,
                [universityId, enrollmentId, status, reason]
            );

            return {
                enrollmentId: result.rows[0].enrollment_id
            };
        }
    );
};

// Change the curriculum version assigned to an enrolment.
const changeProgrammeEnrollmentCurriculum = async (
    userId,
    universityId,
    enrollmentId,
    { curriculumVersionId, reason = null }
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.change_programme_enrollment_curriculum(
                    $1::uuid,
                    $2::uuid,
                    $3::uuid,
                    $4::text
                ) AS enrollment_id`,
                [
                    universityId,
                    enrollmentId,
                    curriculumVersionId,
                    reason
                ]
            );

            return {
                enrollmentId: result.rows[0].enrollment_id
            };
        }
    );
};

// Retrieve curriculum change history for an enrolment.
const getProgrammeEnrollmentCurriculumHistory = async (
    userId,
    universityId,
    enrollmentId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.get_programme_enrollment_curriculum_history(
                    $1::uuid,
                    $2::uuid
                 )`,
                [universityId, enrollmentId]
            );

            return result.rows;
        }
    );
};

module.exports = {
    createProgrammeEnrollment,
    listProgrammeEnrollments,
    getProgrammeEnrollment,
    updateProgrammeEnrollmentStatus,
    changeProgrammeEnrollmentCurriculum,
    getProgrammeEnrollmentCurriculumHistory
};
