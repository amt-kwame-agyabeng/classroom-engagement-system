
const departmentAdminService = require('../services/departmentAdminService');

// Appoint a Department Admin.
const appointDepartmentAdmin = async (req, res, next) => {
    try {
        const result = await departmentAdminService.appointDepartmentAdmin(
            req.auth.userId,
            req.params.universityId,
            req.body.userId
        );

        return res.status(201).json({
            success: true,
            message: 'Department Admin appointed successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// List Department Admin appointments.
const listDepartmentAdminAppointments = async (req, res, next) => {
    try {
        const result = await departmentAdminService.listDepartmentAdminAppointments(
            req.auth.userId,
            req.params.universityId
        );

        return res.status(200).json({
            success: true,
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// List assignments for one appointment.
const listDepartmentAdminAssignments = async (req, res, next) => {
    try {
        const result = await departmentAdminService.listDepartmentAdminAssignments(
            req.auth.userId,
            req.params.universityId,
            req.params.appointmentId
        );

        return res.status(200).json({
            success: true,
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Assign a Department Admin to a department.
const assignDepartmentAdmin = async (req, res, next) => {
    try {
        const result = await departmentAdminService.assignDepartmentAdmin(
            req.auth.userId,
            req.params.universityId,
            req.params.appointmentId,
            req.params.departmentId
        );

        return res.status(201).json({
            success: true,
            message: 'Department Admin assigned to department successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Revoke one department assignment.
const revokeDepartmentAdminAssignment = async (req, res, next) => {
    try {
        const result = await departmentAdminService.revokeDepartmentAdminAssignment(
            req.auth.userId,
            req.params.universityId,
            req.params.assignmentId
        );

        return res.status(200).json({
            success: true,
            message: 'Department Admin department assignment revoked successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Revoke a Department Admin appointment.
const revokeDepartmentAdminAppointment = async (req, res, next) => {
    try {
        const result = await departmentAdminService.revokeDepartmentAdminAppointment(
            req.auth.userId,
            req.params.universityId,
            req.params.appointmentId
        );

        return res.status(200).json({
            success: true,
            message: 'Department Admin appointment revoked successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

module.exports = {
    appointDepartmentAdmin,
    listDepartmentAdminAppointments,
    listDepartmentAdminAssignments,
    assignDepartmentAdmin,
    revokeDepartmentAdminAssignment,
    revokeDepartmentAdminAppointment
};
