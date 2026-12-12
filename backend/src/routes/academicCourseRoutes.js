const express = require('express');
const router = express.Router();

const {
    createAcademicCourse,
    listAcademicCourses,
    getAcademicCourse,
    updateAcademicCourse,
    deactivateAcademicCourse,
    reactivateAcademicCourse
} = require('../controllers/academicCourseController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    academicCourseParamsSchema,
    createAcademicCourseSchema,
    listAcademicCoursesSchema,
    updateAcademicCourseSchema
} = require('../validators/academicCourseValidators');

const universityIdParamsSchema = require('../validators/studentMembershipValidators')
    .universityIdParamsSchema;

router.use(requireAuth);

// Create an academic course.
router.post(
    '/:universityId/academic-courses',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(createAcademicCourseSchema),
    createAcademicCourse
);

// List academic courses.
router.get(
    '/:universityId/academic-courses',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(listAcademicCoursesSchema, 'query'),
    listAcademicCourses
);

// Get one academic course.
router.get(
    '/:universityId/academic-courses/:courseId',
    validateRequest(academicCourseParamsSchema, 'params'),
    getAcademicCourse
);

// Update an academic course.
router.patch(
    '/:universityId/academic-courses/:courseId',
    validateRequest(academicCourseParamsSchema, 'params'),
    validateRequest(updateAcademicCourseSchema),
    updateAcademicCourse
);

// Deactivate an academic course.
router.patch(
    '/:universityId/academic-courses/:courseId/deactivate',
    validateRequest(academicCourseParamsSchema, 'params'),
    deactivateAcademicCourse
);

// Reactivate an academic course.
router.patch(
    '/:universityId/academic-courses/:courseId/reactivate',
    validateRequest(academicCourseParamsSchema, 'params'),
    reactivateAcademicCourse
);

module.exports = router;