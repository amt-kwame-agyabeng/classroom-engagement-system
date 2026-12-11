
const withIdentityContext = require('../utils/withIdentityContext');

// Create an academic programme.
const createAcademicProgramme = async (
    userId,
    universityId,
    {
        departmentId,
        name,
        code,
        awardType = null,
        durationYears = null,
        description = null
    }
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.create_academic_programme(
                    $1::uuid,
                    $2::uuid,
                    $3::text,
                    $4::text,
                    $5::text,
                    $6::numeric,
                    $7::text
                ) AS programme_id`,
                [
                    universityId,
                    departmentId,
                    name,
                    code,
                    awardType,
                    durationYears,
                    description
                ]
            );

            return {
                programmeId: result.rows[0].programme_id
            };
        }
    );
};

// List academic programmes, optionally filtered by department or status.
const listAcademicProgrammes = async (
    userId,
    universityId,
    { departmentId = null, status = null } = {}
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.list_academic_programmes(
                    $1::uuid,
                    $2::uuid,
                    $3::text
                 )`,
                [universityId, departmentId, status]
            );

            return result.rows;
        }
    );
};

// Retrieve one academic programme.
const getAcademicProgramme = async (
    userId,
    universityId,
    programmeId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.get_academic_programme(
                    $1::uuid,
                    $2::uuid
                 )`,
                [universityId, programmeId]
            );

            return result.rows[0] || null;
        }
    );
};

// Update academic programme details.
const updateAcademicProgramme = async (
    userId,
    universityId,
    programmeId,
    {
        name = null,
        code = null,
        awardType = null,
        durationYears = null,
        description = null
    }
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.update_academic_programme(
                    $1::uuid,
                    $2::uuid,
                    $3::text,
                    $4::text,
                    $5::text,
                    $6::numeric,
                    $7::text
                ) AS programme_id`,
                [
                    universityId,
                    programmeId,
                    name,
                    code,
                    awardType,
                    durationYears,
                    description
                ]
            );

            return {
                programmeId: result.rows[0].programme_id
            };
        }
    );
};

// Deactivate an academic programme.
const deactivateAcademicProgramme = async (
    userId,
    universityId,
    programmeId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.deactivate_academic_programme(
                    $1::uuid,
                    $2::uuid
                ) AS programme_id`,
                [universityId, programmeId]
            );

            return {
                programmeId: result.rows[0].programme_id
            };
        }
    );
};


// Reactivate an academic programme.
const reactivateAcademicProgramme = async (
    userId,
    universityId,
    programmeId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            try {
                const result = await client.query(
                    `SELECT app_private.reactivate_academic_programme(
                        $1::uuid,
                        $2::uuid
                    ) AS programme_id`,
                    [universityId, programmeId]
                );

                return {
                    programmeId: result.rows[0].programme_id
                };
            } catch (err) {
                if (
                    err.code === 'P0001' &&
                    err.message === 'Archived programmes cannot be reactivated'
                ) {
                    err.statusCode = 409;
                }

                throw err;
            }
        }
    );
};


// Archive an academic programme.
const archiveAcademicProgramme = async (
    userId,
    universityId,
    programmeId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.archive_academic_programme(
                    $1::uuid,
                    $2::uuid
                ) AS programme_id`,
                [universityId, programmeId]
            );

            return {
                programmeId: result.rows[0].programme_id
            };
        }
    );
};

module.exports = {
    createAcademicProgramme,
    listAcademicProgrammes,
    getAcademicProgramme,
    updateAcademicProgramme,
    deactivateAcademicProgramme,
    reactivateAcademicProgramme,
    archiveAcademicProgramme
};
