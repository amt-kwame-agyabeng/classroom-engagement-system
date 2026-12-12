const Joi = require('joi');

const academicSemesterParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    semesterId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

const createAcademicSemesterSchema = Joi.object({
    name: Joi.string()
        .trim()
        .min(1)
        .max(100)
        .required()
        .messages({
            'any.required': 'Semester name is required.',
            'string.empty': 'Semester name cannot be empty.'
        }),

    semesterNumber: Joi.number()
        .integer()
        .positive()
        .max(32767)
        .required()
        .messages({
            'any.required': 'Semester number is required.',
            'number.positive': 'Semester number must be greater than zero.'
        })
}).unknown(false);

const updateAcademicSemesterSchema = Joi.object({
    name: Joi.string()
        .trim()
        .min(1)
        .max(100)
        .optional(),

    semesterNumber: Joi.number()
        .integer()
        .positive()
        .max(32767)
        .optional()
})
    .min(1)
    .unknown(false);

module.exports = {
    academicSemesterParamsSchema,
    createAcademicSemesterSchema,
    updateAcademicSemesterSchema
};
