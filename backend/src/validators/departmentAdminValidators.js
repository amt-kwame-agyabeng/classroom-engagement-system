
const Joi = require('joi');

// Validate university ID.
const universityIdParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

// Validate university and appointment IDs.
const appointmentParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    appointmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

// Validate university, appointment and department IDs.
const departmentAssignmentParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    appointmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    departmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

// Validate university and assignment IDs.
const assignmentParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    assignmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

// Appoint an existing user as Department Admin.
const appointDepartmentAdminSchema = Joi.object({
    userId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
        .messages({
            'string.guid': 'A valid user ID is required.',
            'any.required': 'User ID is required.'
        })
}).unknown(false);

module.exports = {
    universityIdParamsSchema,
    appointmentParamsSchema,
    departmentAssignmentParamsSchema,
    assignmentParamsSchema,
    appointDepartmentAdminSchema
};
