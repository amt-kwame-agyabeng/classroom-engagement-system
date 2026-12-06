
const withIdentityContext = require('../utils/withIdentityContext');

// Appoint a user as a Department Admin at university level.
const appointDepartmentAdmin = async (userId, universityId, targetUserId) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.appoint_department_admin(
                    $1::uuid,
                    $2::uuid
                ) AS appointment_id`,
                [universityId, targetUserId]
            );

            return {
                appointmentId: result.rows[0].appointment_id
            };
        }
    );
};

// List Department Admin appointments for a university.
const listDepartmentAdminAppointments = async (userId, universityId) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.list_department_admin_appointments(
                    $1::uuid
                 )`,
                [universityId]
            );

            return result.rows;
        }
    );
};

// List department assignments belonging to an appointment.
const listDepartmentAdminAssignments = async (
    userId,
    universityId,
    appointmentId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT *
                 FROM app_private.list_department_admin_assignments(
                    $1::uuid,
                    $2::uuid
                 )`,
                [universityId, appointmentId]
            );

            return result.rows;
        }
    );
};

// Assign an appointed Department Admin to a department.
const assignDepartmentAdmin = async (
    userId,
    universityId,
    appointmentId,
    departmentId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.assign_department_admin(
                    $1::uuid,
                    $2::uuid,
                    $3::uuid
                ) AS assignment_id`,
                [universityId, appointmentId, departmentId]
            );

            return {
                assignmentId: result.rows[0].assignment_id
            };
        }
    );
};

// Revoke one department assignment.
const revokeDepartmentAdminAssignment = async (
    userId,
    universityId,
    assignmentId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.revoke_department_admin_assignment(
                    $1::uuid,
                    $2::uuid
                ) AS assignment_id`,
                [universityId, assignmentId]
            );

            return {
                assignmentId: result.rows[0].assignment_id
            };
        }
    );
};

// Revoke a university-level appointment and its active assignments.
const revokeDepartmentAdminAppointment = async (
    userId,
    universityId,
    appointmentId
) => {
    return withIdentityContext(
        { userId, universityId },
        async (client) => {
            const result = await client.query(
                `SELECT app_private.revoke_department_admin_appointment(
                    $1::uuid,
                    $2::uuid
                ) AS appointment_id`,
                [universityId, appointmentId]
            );

            return {
                appointmentId: result.rows[0].appointment_id
            };
        }
    );
};

module.exports = {
    appointDepartmentAdmin,
    listDepartmentAdminAppointments,
    listDepartmentAdminAssignments,
    assignDepartmentAdmin,
    revokeDepartmentAdminAssignment,
    revokeDepartmentAdminAppointment
};
