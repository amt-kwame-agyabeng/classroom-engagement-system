const express = require('express');
const router = express.Router();

const {
    create,
    list,
    get,
    update
} = require('../controllers/academicYearController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    academicYearParamsSchema,
    createAcademicYearSchema,
    updateAcademicYearSchema
} = require('../validators/academicYearValidators');

const universityIdParamsSchema = require('../validators/studentMembershipValidators')
    .universityIdParamsSchema;

router.use(requireAuth);

// Create an academic year
router.post(
    '/:universityId/academic-years',
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(createAcademicYearSchema),
    create
);

// List academic years
router.get(
    '/:universityId/academic-years',
    validateRequest(universityIdParamsSchema, 'params'),
    list
);

// Get one academic year
router.get(
    '/:universityId/academic-years/:academicYearId',
    validateRequest(academicYearParamsSchema, 'params'),
    get
);

// Update an academic year
router.patch(
    '/:universityId/academic-years/:academicYearId',
    validateRequest(academicYearParamsSchema, 'params'),
    validateRequest(updateAcademicYearSchema),
    update
);

module.exports = router;
