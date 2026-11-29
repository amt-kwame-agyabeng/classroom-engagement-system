const Joi = require('joi');

const createLecturerInvitationSchema = Joi.object({
    email: Joi.string()
        .trim()
        .lowercase()
        .email()
        .max(255)
        .required()
        .messages({
            'string.empty': 'Lecturer email is required',
            'string.email': 'Please provide a valid lecturer email',
            'string.max': 'Email cannot exceed 255 characters',
            'any.required': 'Lecturer email is required'
        }),

    staffId: Joi.string()
        .trim()
        .min(1)
        .max(100)
        .required()
        .messages({
            'string.empty': 'Staff ID is required',
            'string.max': 'Staff ID cannot exceed 100 characters',
            'any.required': 'Staff ID is required'
        }),

    departmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .allow(null)
        .optional()
        .messages({
            'string.guid': 'Department ID must be a valid UUID'
        })
});


const acceptLecturerInvitationSchema = Joi.object({
    token: Joi.string()
        .pattern(/^[a-f0-9]{64}$/)
        .required()
        .messages({
            'string.pattern.base': 'Invitation token is invalid',
            'string.empty': 'Invitation token is required',
            'any.required': 'Invitation token is required'
        })
});



module.exports = {
    createLecturerInvitationSchema,
    acceptLecturerInvitationSchema

};
