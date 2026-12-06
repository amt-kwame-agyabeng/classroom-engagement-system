const express = require('express');

const {
    create,
    list,
    get,
    update,
    deactivate,
    reactivate
} = require('../controllers/departmentController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    departmentParamsSchema,
    createDepartmentSchema,
    listDepartmentsSchema,
    updateDepartmentSchema
} = require('../validators/departmentValidators');

const {
    universityIdParamsSchema
} = require('../validators/studentMembershipValidators');

const router = express.Router();

// All department endpoints require authentication.
router.use(requireAuth);

// Create a department.
router.post(
    '/:universityId/departments',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(createDepartmentSchema),
    create
);

// List assigned departments.
router.get(
    '/:universityId/departments',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(listDepartmentsSchema, 'query'),
    list
);

// Get one department.
router.get(
    '/:universityId/departments/:departmentId',
    validateRequest(departmentParamsSchema, 'params'),
    get
);

// Update a department.
router.patch(
    '/:universityId/departments/:departmentId',
    validateRequest(departmentParamsSchema, 'params'),
    validateRequest(updateDepartmentSchema),
    update
);

// Deactivate a department.
router.patch(
    '/:universityId/departments/:departmentId/deactivate',
    validateRequest(departmentParamsSchema, 'params'),
    deactivate
);

// Reactivate a department.
router.patch(
    '/:universityId/departments/:departmentId/reactivate',
    validateRequest(departmentParamsSchema, 'params'),
    reactivate
);

module.exports = router;
