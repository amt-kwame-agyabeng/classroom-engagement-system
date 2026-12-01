const express = require('express');

const {
    create,
    list,
    get,
    update,
    deactivate,
    reactivate
} = require('../controllers/facultyController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    facultyParamsSchema,
    createFacultySchema,
    listFacultiesSchema,
    updateFacultySchema
} = require('../validators/facultyValidators');

const {
    universityIdParamsSchema
} = require('../validators/studentMembershipValidators');

const router = express.Router();



// All faculty endpoints require authentication.
router.use(requireAuth);

// Create a faculty.
router.post(
    '/:universityId/faculties',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(createFacultySchema),
    create
);

// List faculties.
router.get(
    '/:universityId/faculties',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(listFacultiesSchema, 'query'),
    list
);

// Get one faculty.
router.get(
    '/:universityId/faculties/:facultyId',
    validateRequest(facultyParamsSchema, 'params'),
    get
);

// Update a faculty.
router.patch(
    '/:universityId/faculties/:facultyId',
    validateRequest(facultyParamsSchema, 'params'),
    validateRequest(updateFacultySchema),
    update
);

// Deactivate a faculty.
router.patch(
    '/:universityId/faculties/:facultyId/deactivate',
    validateRequest(facultyParamsSchema, 'params'),
    deactivate
);

// Reactivate a faculty.
router.patch(
    '/:universityId/faculties/:facultyId/reactivate',
    validateRequest(facultyParamsSchema, 'params'),
    reactivate
);

module.exports = router;
