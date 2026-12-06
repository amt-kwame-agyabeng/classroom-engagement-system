
const express = require('express');

const {
    appointDepartmentAdmin,
    listDepartmentAdminAppointments,
    listDepartmentAdminAssignments,
    assignDepartmentAdmin,
    revokeDepartmentAdminAssignment,
    revokeDepartmentAdminAppointment
} = require('../controllers/departmentAdminController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    universityIdParamsSchema,
    appointmentParamsSchema,
    departmentAssignmentParamsSchema,
    assignmentParamsSchema,
    appointDepartmentAdminSchema
} = require('../validators/departmentAdminValidators');

const router = express.Router();

// All Department Admin endpoints require authentication.
router.use(requireAuth);

// Appoint a Department Admin.
router.post(
    '/:universityId/department-admins',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(appointDepartmentAdminSchema),
    appointDepartmentAdmin
);

// List Department Admin appointments.
router.get(
    '/:universityId/department-admins',
    validateRequest(universityIdParamsSchema, 'params'),
    listDepartmentAdminAppointments
);

// List department assignments for an appointment.
router.get(
    '/:universityId/department-admins/:appointmentId/departments',
    validateRequest(appointmentParamsSchema, 'params'),
    listDepartmentAdminAssignments
);

// Assign a Department Admin to a department.
router.post(
    '/:universityId/department-admins/:appointmentId/departments/:departmentId',
    validateRequest(departmentAssignmentParamsSchema, 'params'),
    assignDepartmentAdmin
);

// Revoke one department assignment.
router.delete(
    '/:universityId/department-admin-assignments/:assignmentId',
    validateRequest(assignmentParamsSchema, 'params'),
    revokeDepartmentAdminAssignment
);

// Revoke a Department Admin appointment.
router.delete(
    '/:universityId/department-admins/:appointmentId',
    validateRequest(appointmentParamsSchema, 'params'),
    revokeDepartmentAdminAppointment
);

module.exports = router;
