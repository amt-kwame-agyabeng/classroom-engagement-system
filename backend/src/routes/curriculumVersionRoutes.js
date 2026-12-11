const express = require('express');

const {
    create,
    list,
    get,
    update,
    setCurrent
} = require('../controllers/curriculumVersionController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    curriculumVersionProgrammeParamsSchema,
    curriculumVersionParamsSchema,
    createCurriculumVersionSchema,
    updateCurriculumVersionSchema
} = require('../validators/curriculumVersionValidators');

const router = express.Router();

// All curriculum version endpoints require authentication.
router.use(requireAuth);

// Create a curriculum version.
router.post(
    '/:universityId/programmes/:programmeId/curriculum-versions',
    validateRequest(curriculumVersionProgrammeParamsSchema, 'params'),
    validateRequest(createCurriculumVersionSchema),
    create
);

// List curriculum versions.
router.get(
    '/:universityId/programmes/:programmeId/curriculum-versions',
    validateRequest(curriculumVersionProgrammeParamsSchema, 'params'),
    list
);

// Get one curriculum version.
router.get(
    '/:universityId/programmes/:programmeId/curriculum-versions/:curriculumVersionId',
    validateRequest(curriculumVersionParamsSchema, 'params'),
    get
);

// Update a curriculum version.
router.patch(
    '/:universityId/programmes/:programmeId/curriculum-versions/:curriculumVersionId',
    validateRequest(curriculumVersionParamsSchema, 'params'),
    validateRequest(updateCurriculumVersionSchema),
    update
);

// Set the current curriculum version.
router.patch(
    '/:universityId/programmes/:programmeId/curriculum-versions/:curriculumVersionId/set-current',
    validateRequest(curriculumVersionParamsSchema, 'params'),
    setCurrent
);

module.exports = router;
