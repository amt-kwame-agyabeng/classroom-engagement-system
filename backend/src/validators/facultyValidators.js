const Joi = require('joi');

// Validate university and faculty IDs in route parameters.
const facultyParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    facultyId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

// Create a faculty.
const createFacultySchema = Joi.object({
    name: Joi.string()
        .trim()
        .min(2)
        .max(200)
        .required()
        .messages({
            'string.empty': 'Faculty name is required.',
            'string.min': 'Faculty name must be at least 2 characters.',
            'string.max': 'Faculty name cannot exceed 200 characters.',
            'any.required': 'Faculty name is required.'
        }),

    code: Joi.string()
        .trim()
        .max(50)
        .allow('', null)
        .optional(),

    description: Joi.string()
        .trim()
        .allow('', null)
        .optional()
});

// List faculties pagination.
const listFacultiesSchema = Joi.object({
    limit: Joi.number()
        .integer()
        .min(1)
        .max(100)
        .default(50),

    offset: Joi.number()
        .integer()
        .min(0)
        .default(0)
});

// Update a faculty.
const updateFacultySchema = Joi.object({
    name: Joi.string()
        .trim()
        .min(2)
        .max(200),

    code: Joi.string()
        .trim()
        .max(50)
        .allow('', null),

    description: Joi.string()
        .trim()
        .allow('', null)
})
    .min(1)
    .unknown(false)
    .messages({
        'object.min': 'At least one faculty field must be provided for update.'
    });

module.exports = {
    facultyParamsSchema,
    createFacultySchema,
    listFacultiesSchema,
    updateFacultySchema
};
