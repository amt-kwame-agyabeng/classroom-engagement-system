const express = require('express');

const {
    submitApplication
} = require('../controllers/universityController');

const {
    createInvitation,
    acceptInvitation
} = require('../controllers/lecturerInvitationController');

const {
    submitRequest,
    getMyStatus,
    listRequests,
    approveRequest,
    rejectRequest
} = require('../controllers/studentMembershipController');

const requireAuth = require('../middleware/requireAuth');
const validateRequest = require('../middleware/validateRequest');

const {
    universityApplicationSchema
} = require('../validators/universityValidators');

const {
    createLecturerInvitationSchema,
    acceptLecturerInvitationSchema
} = require('../validators/lecturerInvitationValidators');

const {
    universityIdParamsSchema,
    submitMembershipRequestSchema,
    membershipRequestParamsSchema,
    listMembershipRequestsSchema,
    rejectMembershipRequestSchema
} = require('../validators/studentMembershipValidators');

const router = express.Router();
const facultyRoutes = require('./facultyRoutes');
const departmentAdminRoutes = require('./departmentAdminRoutes');
const departmentRoutes = require('./departmentRoutes');
const programmeEnrollmentRoutes = require('./programmeEnrollmentRoutes');
const programmeRoutes = require('./programmeRoutes');
const curriculumVersionRoutes = require('./curriculumVersionRoutes');


// Public university application submission
router.post(
    '/applications',
    validateRequest(universityApplicationSchema),
    submitApplication
);

// Faculty management routes.
router.use('/', facultyRoutes);
// Department Admin management routes.
router.use('/', departmentAdminRoutes);
// Department management routes.
router.use('/', departmentRoutes);
// Academic programme management routes.
router.use('/', programmeRoutes);
// Programme enrolment management routes.
router.use('/', programmeEnrollmentRoutes);
// Curriculum version management routes.
router.use('/', curriculumVersionRoutes);

// Create a lecturer invitation for a university
router.post(
    '/:universityId/lecturer-invitations',
    requireAuth,
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(createLecturerInvitationSchema),
    createInvitation
);

// Accept a lecturer invitation
router.post(
    '/lecturer-invitations/accept',
    requireAuth,
    validateRequest(acceptLecturerInvitationSchema),
    acceptInvitation
);

// Submit a student membership request
router.post(
    '/:universityId/membership-requests',
    requireAuth,
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(submitMembershipRequestSchema),
    submitRequest
);

// Get the authenticated user's membership status
router.get(
    '/:universityId/membership-requests/me',
    requireAuth,
    validateRequest(universityIdParamsSchema, 'params'),
    getMyStatus
);

// List pending membership requests for University Admin review
router.get(
    '/:universityId/membership-requests',
    requireAuth,
    validateRequest(universityIdParamsSchema, 'params'),
    validateRequest(listMembershipRequestsSchema, 'query'),
    listRequests
);

// Approve a student membership request
router.post(
    '/:universityId/membership-requests/:requestId/approve',
    requireAuth,
    validateRequest(membershipRequestParamsSchema, 'params'),
    approveRequest
);

// Reject a student membership request
router.post(
    '/:universityId/membership-requests/:requestId/reject',
    requireAuth,
    validateRequest(membershipRequestParamsSchema, 'params'),
    validateRequest(rejectMembershipRequestSchema),
    rejectRequest
);

module.exports = router;