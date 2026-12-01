const withIdentityContext = require('../utils/withIdentityContext');

// Create a faculty.
const createFaculty = async (userId, universityId, facultyData) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const { name, code = null, description = null } = facultyData;

            const result = await client.query(
                `SELECT app_private.create_faculty(
                    $1::uuid,
                    $2::varchar,
                    $3::varchar,
                    $4::text
                ) AS faculty_id`,
                [universityId, name, code, description]
            );

            return {
                facultyId: result.rows[0].faculty_id
            };
        }
    );
};


// List faculties for a university.
const listFaculties = async (
    userId,
    universityId,
    { limit = 50, offset = 0 } = {}
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.list_faculties($1::uuid)
                 LIMIT $2::integer
                 OFFSET $3::integer`,
                [universityId, limit, offset]
            );

            return result.rows;
        }
    );
};

// Retrieve one faculty.
const getFaculty = async (userId, universityId, facultyId) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.get_faculty(
                    $1::uuid,
                    $2::uuid
                 )`,
                [universityId, facultyId]
            );

            return result.rows[0] || null;
        }
    );
};

// Update a faculty.
const updateFaculty = async (
    userId,
    universityId,
    facultyId,
    updates
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.update_faculty(
                    $1::uuid,
                    $2::uuid,
                    $3::jsonb
                ) AS faculty_id`,
                [universityId, facultyId, JSON.stringify(updates)]
            );

            return {
                facultyId: result.rows[0].faculty_id
            };
        }
    );
};

// Deactivate a faculty.
const deactivateFaculty = async (userId, universityId, facultyId) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.deactivate_faculty(
                    $1::uuid,
                    $2::uuid
                ) AS faculty_id`,
                [universityId, facultyId]
            );

            return {
                facultyId: result.rows[0].faculty_id
            };
        }
    );
};

// Reactivate a faculty.
const reactivateFaculty = async (userId, universityId, facultyId) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.reactivate_faculty(
                    $1::uuid,
                    $2::uuid
                ) AS faculty_id`,
                [universityId, facultyId]
            );

            return {
                facultyId: result.rows[0].faculty_id
            };
        }
    );
};

module.exports = {
    createFaculty,
    listFaculties,
    getFaculty,
    updateFaculty,
    deactivateFaculty,
    reactivateFaculty
};
