const withIdentityContext = require('../utils/withIdentityContext');

// Create a curriculum version.
const createCurriculumVersion = async (
    userId,
    universityId,
    programmeId,
    {
        versionLabel,
        effectiveFrom,
        effectiveTo = null,
        description = null
    }
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.create_curriculum_version(
                    $1::uuid,
                    $2::uuid,
                    $3::text,
                    $4::date,
                    $5::date,
                    $6::text
                ) AS curriculum_version_id`,
                [
                    universityId,
                    programmeId,
                    versionLabel,
                    effectiveFrom,
                    effectiveTo,
                    description
                ]
            );

            return {
                curriculumVersionId: result.rows[0].curriculum_version_id
            };
        }
    );
};

// List current and historical curriculum versions.
const listCurriculumVersions = async (
    userId,
    universityId,
    programmeId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.list_curriculum_versions(
                    $1::uuid,
                    $2::uuid
                 )`,
                [universityId, programmeId]
            );

            return result.rows;
        }
    );
};

// Retrieve one curriculum version.
const getCurriculumVersion = async (
    userId,
    universityId,
    programmeId,
    curriculumVersionId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.get_curriculum_version(
                    $1::uuid,
                    $2::uuid,
                    $3::uuid
                 )`,
                [universityId, programmeId, curriculumVersionId]
            );

            return result.rows[0] || null;
        }
    );
};

// Update curriculum version details.
const updateCurriculumVersion = async (
    userId,
    universityId,
    programmeId,
    curriculumVersionId,
    {
        versionLabel,
        description,
        effectiveFrom,
        effectiveTo
    }
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.update_curriculum_version(
                    $1::uuid,
                    $2::uuid,
                    $3::uuid,
                    $4::text,
                    $5::text,
                    $6::date,
                    $7::date
                ) AS curriculum_version_id`,
                [
                    universityId,
                    programmeId,
                    curriculumVersionId,
                    versionLabel,
                    description,
                    effectiveFrom,
                    effectiveTo
                ]
            );

            return {
                curriculumVersionId: result.rows[0].curriculum_version_id
            };
        }
    );
};

// Set the current curriculum version.
const setCurrentCurriculumVersion = async (
    userId,
    universityId,
    programmeId,
    curriculumVersionId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.set_current_curriculum_version(
                    $1::uuid,
                    $2::uuid,
                    $3::uuid
                ) AS curriculum_version_id`,
                [universityId, programmeId, curriculumVersionId]
            );

            return {
                curriculumVersionId: result.rows[0].curriculum_version_id
            };
        }
    );
};

module.exports = {
    createCurriculumVersion,
    listCurriculumVersions,
    getCurriculumVersion,
    updateCurriculumVersion,
    setCurrentCurriculumVersion
};
