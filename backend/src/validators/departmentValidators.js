const Joi = require('joi');

// Validate university and department IDs in route parameters.
const departmentParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    departmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

// Create a department.
const createDepartmentSchema = Joi.object({
    facultyId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
        .messages({
            'any.required': 'Faculty ID is required.',
            'string.guid': 'A valid faculty ID is required.'
        }),

    name: Joi.string()
        .trim()
        .min(2)
        .max(200)
        .required()
        .messages({
            'string.empty': 'Department name is required.',
            'string.min': 'Department name must be at least 2 characters.',
            'string.max': 'Department name cannot exceed 200 characters.',
            'any.required': 'Department name is required.'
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

// List departments pagination.
const listDepartmentsSchema = Joi.object({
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

// Update a department.
const updateDepartmentSchema = Joi.object({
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
        'object.min': 'At least one department field must be provided for update.'
    });

module.exports = {
    departmentParamsSchema,
    createDepartmentSchema,
    listDepartmentsSchema,
    updateDepartmentSchema
};
