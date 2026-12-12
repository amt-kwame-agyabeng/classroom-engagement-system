const express = require('express');
const router = express.Router();

const {
    create,
    list,
    get,
    update
} = require('../controllers/academicSemesterController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    academicSemesterParamsSchema,
    createAcademicSemesterSchema,
    updateAcademicSemesterSchema
} = require('../validators/academicSemesterValidators');

const universityIdParamsSchema = require('../validators/studentMembershipValidators')
    .universityIdParamsSchema;

router.use(requireAuth);

// Create an academic semester
router.post(
    '/:universityId/academic-semesters',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(createAcademicSemesterSchema),
    create
);

// List academic semesters
router.get(
    '/:universityId/academic-semesters',
    validateRequest(universityIdParamsSchema, 'params'),
    list
);

// Get one academic semester
router.get(
    '/:universityId/academic-semesters/:semesterId',
    validateRequest(academicSemesterParamsSchema, 'params'),
    get
);

// Update an academic semester
router.patch(
    '/:universityId/academic-semesters/:semesterId',
    validateRequest(academicSemesterParamsSchema, 'params'),
    validateRequest(updateAcademicSemesterSchema),
    update
);

module.exports = router;
