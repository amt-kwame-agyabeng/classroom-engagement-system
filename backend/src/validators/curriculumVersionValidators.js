const Joi = require('joi');

const uuidSchema = Joi.string()
    .guid({ version: ['uuidv4', 'uuidv5'] });

const curriculumVersionProgrammeParamsSchema = Joi.object({
    universityId: uuidSchema.required(),
    programmeId: uuidSchema.required()
}).unknown(false);

const curriculumVersionParamsSchema = Joi.object({
    universityId: uuidSchema.required(),
    programmeId: uuidSchema.required(),
    curriculumVersionId: uuidSchema.required()
}).unknown(false);

const createCurriculumVersionSchema = Joi.object({
    versionLabel: Joi.string()
        .trim()
        .min(1)
        .max(50)
        .required()
        .messages({
            'any.required': 'Version label is required.',
            'string.empty': 'Version label cannot be empty.',
            'string.max': 'Version label cannot exceed 50 characters.'
        }),

    effectiveFrom: Joi.date()
        .iso()
        .required()
        .messages({
            'any.required': 'Effective start date is required.',
            'date.format': 'A valid ISO effective start date is required.'
        }),

    effectiveTo: Joi.date()
        .iso()
        .min(Joi.ref('effectiveFrom'))
        .allow(null)
        .optional()
        .messages({
            'date.min': 'Effective end date cannot precede the start date.'
        }),

    description: Joi.string()
        .trim()
        .allow('', null)
        .optional()
}).unknown(false);

const updateCurriculumVersionSchema = Joi.object({
    versionLabel: Joi.string()
        .trim()
        .min(1)
        .max(50)
        .required(),

    description: Joi.string()
        .trim()
        .allow('', null)
        .required(),

    effectiveFrom: Joi.date()
        .iso()
        .required(),

    effectiveTo: Joi.date()
        .iso()
        .min(Joi.ref('effectiveFrom'))
        .allow(null)
        .required()
        .messages({
            'date.min': 'Effective end date cannot precede the start date.'
        })
}).unknown(false);

module.exports = {
    curriculumVersionProgrammeParamsSchema,
    curriculumVersionParamsSchema,
    createCurriculumVersionSchema,
    updateCurriculumVersionSchema
};
