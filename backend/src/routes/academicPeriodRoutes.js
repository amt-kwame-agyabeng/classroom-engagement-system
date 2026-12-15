const express = require('express');
const router = express.Router();

const {
    create,
    list,
    get,
    update
} = require('../controllers/academicPeriodController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    academicPeriodParamsSchema,
    createAcademicPeriodSchema,
    updateAcademicPeriodSchema
} = require('../validators/academicPeriodValidators');

const universityIdParamsSchema = require('../validators/studentMembershipValidators')
    .universityIdParamsSchema;

router.use(requireAuth);

// Create an academic period
router.post(
    '/:universityId/academic-periods',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(createAcademicPeriodSchema),
    create
);

// List academic periods
router.get(
    '/:universityId/academic-periods',
    validateRequest(universityIdParamsSchema, 'params'),
    list
);

// Get one academic period
router.get(
    '/:universityId/academic-periods/:academicPeriodId',
    validateRequest(academicPeriodParamsSchema, 'params'),
    get
);

// Update an academic period
router.patch(
    '/:universityId/academic-periods/:academicPeriodId',
    validateRequest(academicPeriodParamsSchema, 'params'),
    validateRequest(updateAcademicPeriodSchema),
    update
);

module.exports = router;
