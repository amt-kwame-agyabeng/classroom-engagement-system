
const Joi = require('joi');

// Validate university and enrolment IDs in route parameters.
const programmeEnrollmentParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    enrollmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

// Create a programme enrolment.
const createProgrammeEnrollmentSchema = Joi.object({
    studentUserId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
        .messages({
            'any.required': 'Student user ID is required.',
            'string.guid': 'A valid student user ID is required.'
        }),

    programmeId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
        .messages({
            'any.required': 'Programme ID is required.',
            'string.guid': 'A valid programme ID is required.'
        }),

    curriculumVersionId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
        .messages({
            'any.required': 'Curriculum version ID is required.',
            'string.guid': 'A valid curriculum version ID is required.'
        })
});

// Filter programme enrolments by status.
const listProgrammeEnrollmentsSchema = Joi.object({
    status: Joi.string()
        .valid('active', 'suspended', 'withdrawn', 'completed')
        .optional()
});

// Update programme enrolment status.
const updateProgrammeEnrollmentStatusSchema = Joi.object({
    status: Joi.string()
        .valid('active', 'suspended', 'withdrawn', 'completed')
        .required()
        .messages({
            'any.required': 'Programme enrolment status is required.',
            'any.only': 'Status must be active, suspended, withdrawn, or completed.'
        }),

    reason: Joi.string()
        .trim()
        .allow('', null)
        .optional()
})
    .unknown(false);

// Change the curriculum version.
const changeProgrammeEnrollmentCurriculumSchema = Joi.object({
    curriculumVersionId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
        .messages({
            'any.required': 'Curriculum version ID is required.',
            'string.guid': 'A valid curriculum version ID is required.'
        }),

    reason: Joi.string()
        .trim()
        .allow('', null)
        .optional()
})
    .unknown(false);

module.exports = {
    programmeEnrollmentParamsSchema,
    createProgrammeEnrollmentSchema,
    listProgrammeEnrollmentsSchema,
    updateProgrammeEnrollmentStatusSchema,
    changeProgrammeEnrollmentCurriculumSchema
};
