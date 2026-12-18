const withIdentityContext = require('../utils/withIdentityContext');

const createCourseOffering = async (
    userId,
    universityId,
    offeringData
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT app_private.create_course_offering(
                $1::uuid,
                $2::uuid,
                $3::uuid,
                $4::text
            ) AS course_offering_id`,
            [
                universityId,
                offeringData.academicCourseId,
                offeringData.academicPeriodId,
                offeringData.offeringCode ?? null
            ]
        );

        return {
            offeringId: result.rows[0].course_offering_id
        };
    });
};

const listCourseOfferings = async (userId, universityId) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.list_course_offerings($1::uuid)`,
            [universityId]
        );

        return result.rows;
    });
};

const getCourseOffering = async (
    userId,
    universityId,
    offeringId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.get_course_offering(
                $1::uuid,
                $2::uuid
             )`,
            [universityId, offeringId]
        );

        return result.rows[0] || null;
    });
};

const updateCourseOffering = async (
    userId,
    universityId,
    offeringId,
    offeringData
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const existingResult = await client.query(
            `SELECT *
             FROM app_private.get_course_offering(
                $1::uuid,
                $2::uuid
             )`,
            [universityId, offeringId]
        );

        const existingOffering = existingResult.rows[0];

        if (!existingOffering) {
            return null;
        }

        const offeringCode =
            offeringData.offeringCode !== undefined
                ? offeringData.offeringCode
                : existingOffering.offering_code;

        const status =
            offeringData.status ??
            existingOffering.status;

        const result = await client.query(
            `SELECT app_private.update_course_offering(
                $1::uuid,
                $2::uuid,
                $3::text,
                $4::text
            ) AS course_offering_id`,
            [
                universityId,
                offeringId,
                offeringCode,
                status
            ]
        );

        return {
            offeringId: result.rows[0].course_offering_id
        };
    });
};

const addOfferingProgramme = async (
    userId,
    universityId,
    offeringId,
    curriculumVersionId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT app_private.add_offering_programme(
                $1::uuid,
                $2::uuid,
                $3::uuid
            ) AS association_id`,
            [
                universityId,
                offeringId,
                curriculumVersionId
            ]
        );

        return {
            associationId: result.rows[0].association_id
        };
    });
};

const listOfferingProgrammes = async (
    userId,
    universityId,
    offeringId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const result = await client.query(
            `SELECT *
             FROM app_private.list_offering_programmes(
                $1::uuid,
                $2::uuid
             )`,
            [
                universityId,
                offeringId
            ]
        );

        return result.rows;
    });
};

const removeOfferingProgramme = async (
    userId,
    universityId,
    offeringId,
    associationId
) => {
    return withIdentityContext({ userId, universityId }, async (client) => {
        const associationResult = await client.query(
            `SELECT association_id
             FROM app_private.list_offering_programmes(
                $1::uuid,
                $2::uuid
             )
             WHERE association_id = $3::uuid`,
            [
                universityId,
                offeringId,
                associationId
            ]
        );

        if (associationResult.rows.length === 0) {
            return null;
        }

        const result = await client.query(
            `SELECT app_private.remove_offering_programme(
                $1::uuid,
                $2::uuid
            ) AS association_id`,
            [
                universityId,
                associationId
            ]
        );

        return {
            associationId: result.rows[0].association_id
        };
    });
};

module.exports = {
    createCourseOffering,
    listCourseOfferings,
    getCourseOffering,
    updateCourseOffering,
    addOfferingProgramme,
    listOfferingProgrammes,
    removeOfferingProgramme
};
