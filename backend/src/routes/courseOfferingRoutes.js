const express = require('express');

const courseOfferingController = require('../controllers/courseOfferingController');
const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    universityIdParamsSchema,
    courseOfferingParamsSchema,
    offeringAssociationParamsSchema,
    createCourseOfferingSchema,
    updateCourseOfferingSchema,
    addOfferingProgrammeSchema
} = require('../validators/courseOfferingValidators');

const router = express.Router();

router.use(requireAuth);

// Create a course offering.
router.post(
    '/:universityId/course-offerings',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(createCourseOfferingSchema),
    courseOfferingController.createCourseOffering
);

// List all course offerings for a university.
router.get(
    '/:universityId/course-offerings',
    validateRequest(universityIdParamsSchema, 'params'),
    courseOfferingController.listCourseOfferings
);

// Retrieve one course offering.
router.get(
    '/:universityId/course-offerings/:offeringId',
    validateRequest(courseOfferingParamsSchema, 'params'),
    courseOfferingController.getCourseOffering
);

// Update a course offering.
router.patch(
    '/:universityId/course-offerings/:offeringId',
    validateRequest(courseOfferingParamsSchema, 'params'),
    validateRequest(updateCourseOfferingSchema),
    courseOfferingController.updateCourseOffering
);

// Add a curriculum version to an offering.
router.post(
    '/:universityId/course-offerings/:offeringId/programmes',
    validateRequest(courseOfferingParamsSchema, 'params'),
    validateRequest(addOfferingProgrammeSchema),
    courseOfferingController.addOfferingProgramme
);

// List curriculum versions associated with an offering.
router.get(
    '/:universityId/course-offerings/:offeringId/programmes',
    validateRequest(courseOfferingParamsSchema, 'params'),
    courseOfferingController.listOfferingProgrammes
);

// Remove a curriculum association.
router.delete(
    '/:universityId/course-offerings/:offeringId/programmes/:associationId',
    validateRequest(offeringAssociationParamsSchema, 'params'),
    courseOfferingController.removeOfferingProgramme
);

module.exports = router;
