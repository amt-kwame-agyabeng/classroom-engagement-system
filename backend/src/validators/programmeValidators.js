const Joi = require('joi');

// Validate university and programme IDs in route parameters.
const programmeParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    programmeId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

// Create an academic programme.
const createAcademicProgrammeSchema = Joi.object({
    departmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
        .messages({
            'any.required': 'Department ID is required.',
            'string.guid': 'A valid department ID is required.'
        }),

    name: Joi.string()
        .trim()
        .min(2)
        .max(255)
        .required()
        .messages({
            'any.required': 'Programme name is required.',
            'string.empty': 'Programme name cannot be empty.'
        }),

    code: Joi.string()
        .trim()
        .min(1)
        .max(50)
        .required()
        .messages({
            'any.required': 'Programme code is required.',
            'string.empty': 'Programme code cannot be empty.'
        }),

    awardType: Joi.string()
        .trim()
        .max(100)
        .allow('', null)
        .optional(),

    durationYears: Joi.number()
        .positive()
        .allow(null)
        .optional(),

    description: Joi.string()
        .trim()
        .allow('', null)
        .optional()
})
    .unknown(false);

// Filter academic programmes.
const listAcademicProgrammesSchema = Joi.object({
    departmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .optional(),

    status: Joi.string()
        .valid('active', 'inactive', 'archived')
        .optional()
})
    .unknown(false);

// Update an academic programme.
const updateAcademicProgrammeSchema = Joi.object({
    name: Joi.string()
        .trim()
        .min(2)
        .max(255)
        .optional(),

    code: Joi.string()
        .trim()
        .min(1)
        .max(50)
        .optional(),

    awardType: Joi.string()
        .trim()
        .max(100)
        .allow('', null)
        .optional(),

    durationYears: Joi.number()
        .positive()
        .allow(null)
        .optional(),

    description: Joi.string()
        .trim()
        .allow('', null)
        .optional()
})
    .min(1)
    .unknown(false);

module.exports = {
    programmeParamsSchema,
    createAcademicProgrammeSchema,
    listAcademicProgrammesSchema,
    updateAcademicProgrammeSchema
};