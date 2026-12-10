
const express = require('express');

const {
    create,
    list,
    get,
    updateStatus,
    changeCurriculum,
    getCurriculumHistory
} = require('../controllers/programmeEnrollmentController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    programmeEnrollmentParamsSchema,
    createProgrammeEnrollmentSchema,
    listProgrammeEnrollmentsSchema,
    updateProgrammeEnrollmentStatusSchema,
    changeProgrammeEnrollmentCurriculumSchema
} = require('../validators/programmeEnrollmentValidators');

const {
    universityIdParamsSchema
} = require('../validators/studentMembershipValidators');

const router = express.Router();

// All programme enrolment endpoints require authentication.
router.use(requireAuth);

// Create a programme enrolment.
router.post(
    '/:universityId/programme-enrollments',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(createProgrammeEnrollmentSchema),
    create
);

// List programme enrolments.
router.get(
    '/:universityId/programme-enrollments',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(listProgrammeEnrollmentsSchema, 'query'),
    list
);

// Get one programme enrolment.
router.get(
    '/:universityId/programme-enrollments/:enrollmentId',
    validateRequest(programmeEnrollmentParamsSchema, 'params'),
    get
);

// Update programme enrolment status.
router.patch(
    '/:universityId/programme-enrollments/:enrollmentId/status',
    validateRequest(programmeEnrollmentParamsSchema, 'params'),
    validateRequest(updateProgrammeEnrollmentStatusSchema),
    updateStatus
);

// Change the curriculum version.
router.patch(
    '/:universityId/programme-enrollments/:enrollmentId/curriculum',
    validateRequest(programmeEnrollmentParamsSchema, 'params'),
    validateRequest(changeProgrammeEnrollmentCurriculumSchema),
    changeCurriculum
);

// Get curriculum change history.
router.get(
    '/:universityId/programme-enrollments/:enrollmentId/curriculum-history',
    validateRequest(programmeEnrollmentParamsSchema, 'params'),
    getCurriculumHistory
);

module.exports = router;
