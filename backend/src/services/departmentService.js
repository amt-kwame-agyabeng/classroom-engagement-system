const withIdentityContext = require('../utils/withIdentityContext');

// Create a department. The creating Department Admin is assigned automatically.
const createDepartment = async (userId, universityId, departmentData) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const { facultyId, name, code = null, description = null } = departmentData;

            const result = await client.query(
                `SELECT app_private.create_department(
                    $1::uuid,
                    $2::uuid,
                    $3::text,
                    $4::text,
                    $5::text
                ) AS department_id`,
                [universityId, facultyId, name, code, description]
            );

            return {
                departmentId: result.rows[0].department_id
            };
        }
    );
};

// List departments assigned to the current Department Admin.
const listDepartments = async (
    userId,
    universityId,
    { limit = 50, offset = 0 } = {}
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.list_departments($1::uuid)
                 LIMIT $2::integer
                 OFFSET $3::integer`,
                [universityId, limit, offset]
            );

            return result.rows;
        }
    );
};

// Retrieve one assigned department.
const getDepartment = async (userId, universityId, departmentId) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.get_department(
                    $1::uuid,
                    $2::uuid
                 )`,
                [universityId, departmentId]
            );

            return result.rows[0] || null;
        }
    );
};

// Update a department's name, code, or description.
const updateDepartment = async (
    userId,
    universityId,
    departmentId,
    updates
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.update_department(
                    $1::uuid,
                    $2::uuid,
                    $3::jsonb
                ) AS department_id`,
                [universityId, departmentId, JSON.stringify(updates)]
            );

            return {
                departmentId: result.rows[0].department_id
            };
        }
    );
};

// Deactivate a department.
const deactivateDepartment = async (userId, universityId, departmentId) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.deactivate_department(
                    $1::uuid,
                    $2::uuid
                ) AS department_id`,
                [universityId, departmentId]
            );

            return {
                departmentId: result.rows[0].department_id
            };
        }
    );
};

// Reactivate a department.
const reactivateDepartment = async (userId, universityId, departmentId) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.reactivate_department(
                    $1::uuid,
                    $2::uuid
                ) AS department_id`,
                [universityId, departmentId]
            );

            return {
                departmentId: result.rows[0].department_id
            };
        }
    );
};

module.exports = {
    createDepartment,
    listDepartments,
    getDepartment,
    updateDepartment,
    deactivateDepartment,
    reactivateDepartment
};
