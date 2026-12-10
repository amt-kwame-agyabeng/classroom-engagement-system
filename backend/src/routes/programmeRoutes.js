const express = require('express');

const {
    create,
    list,
    get,
    update,
    deactivate,
    reactivate,
    archive
} = require('../controllers/programmeController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    programmeParamsSchema,
    createAcademicProgrammeSchema,
    listAcademicProgrammesSchema,
    updateAcademicProgrammeSchema
} = require('../validators/programmeValidators');

const {
    universityIdParamsSchema
} = require('../validators/studentMembershipValidators');

const router = express.Router();

// All academic programme endpoints require authentication.
router.use(requireAuth);

// Create an academic programme.
router.post(
    '/:universityId/programmes',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(createAcademicProgrammeSchema),
    create
);

// List academic programmes.
router.get(
    '/:universityId/programmes',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(listAcademicProgrammesSchema, 'query'),
    list
);

// Get one academic programme.
router.get(
    '/:universityId/programmes/:programmeId',
    validateRequest(programmeParamsSchema, 'params'),
    get
);

// Update an academic programme.
router.patch(
    '/:universityId/programmes/:programmeId',
    validateRequest(programmeParamsSchema, 'params'),
    validateRequest(updateAcademicProgrammeSchema),
    update
);

// Deactivate an academic programme.
router.patch(
    '/:universityId/programmes/:programmeId/deactivate',
    validateRequest(programmeParamsSchema, 'params'),
    deactivate
);

// Reactivate an academic programme.
router.patch(
    '/:universityId/programmes/:programmeId/reactivate',
    validateRequest(programmeParamsSchema, 'params'),
    reactivate
);

// Archive an academic programme.
router.patch(
    '/:universityId/programmes/:programmeId/archive',
    validateRequest(programmeParamsSchema, 'params'),
    archive
);

module.exports = router;