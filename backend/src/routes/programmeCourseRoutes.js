const express = require('express');
const router = express.Router();

const programmeCourseController = require('../controllers/programmeCourseController');
const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    programmeCourseParamsSchema,
    addProgrammeCourseSchema,
    updateProgrammeCourseSchema
} = require('../validators/programmeCourseValidators');

router.use(requireAuth);

// Add a course to a curriculum version
router.post(
    '/:universityId/programmes/:programmeId/curriculum-versions/:curriculumVersionId/courses',
    validateRequest(programmeCourseParamsSchema, 'params'),
    validateRequest(addProgrammeCourseSchema),
    programmeCourseController.addProgrammeCourse
);

// List courses in a curriculum version
router.get(
    '/:universityId/programmes/:programmeId/curriculum-versions/:curriculumVersionId/courses',
    validateRequest(programmeCourseParamsSchema, 'params'),
    programmeCourseController.listProgrammeCourses
);

// Get one programme course
router.get(
    '/:universityId/programmes/:programmeId/curriculum-versions/:curriculumVersionId/courses/:programmeCourseId',
    validateRequest(programmeCourseParamsSchema, 'params'),
    programmeCourseController.getProgrammeCourse
);

// Update a programme course
router.patch(
    '/:universityId/programmes/:programmeId/curriculum-versions/:curriculumVersionId/courses/:programmeCourseId',
    validateRequest(programmeCourseParamsSchema, 'params'),
    validateRequest(updateProgrammeCourseSchema),
    programmeCourseController.updateProgrammeCourse
);

// Remove a programme course
router.delete(
    '/:universityId/programmes/:programmeId/curriculum-versions/:curriculumVersionId/courses/:programmeCourseId',
    validateRequest(programmeCourseParamsSchema, 'params'),
    programmeCourseController.removeProgrammeCourse
);

module.exports = router;