
const Joi = require('joi');

// Validate university and course IDs in route parameters.
const academicCourseParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    courseId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

// Create an academic course.
const createAcademicCourseSchema = Joi.object({
    departmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .allow(null)
        .optional(),

    courseCode: Joi.string()
        .trim()
        .min(1)
        .max(50)
        .required()
        .messages({
            'any.required': 'Course code is required.',
            'string.empty': 'Course code cannot be empty.'
        }),

    title: Joi.string()
        .trim()
        .min(1)
        .max(255)
        .required()
        .messages({
            'any.required': 'Course title is required.',
            'string.empty': 'Course title cannot be empty.'
        }),

    description: Joi.string()
        .trim()
        .allow('', null)
        .optional(),

    creditHours: Joi.number()
        .positive()
        .allow(null)
        .optional()
}).unknown(false);

// Filter academic courses.
const listAcademicCoursesSchema = Joi.object({
    departmentId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .optional(),

    isActive: Joi.boolean()
        .optional()
}).unknown(false);

// Update academic course details.
const updateAcademicCourseSchema = Joi.object({
    courseCode: Joi.string()
        .trim()
        .min(1)
        .max(50)
        .optional(),

    title: Joi.string()
        .trim()
        .min(1)
        .max(255)
        .optional(),

    description: Joi.string()
        .trim()
        .allow('', null)
        .optional(),

    creditHours: Joi.number()
        .positive()
        .allow(null)
        .optional()
})
    .min(1)
    .unknown(false);

module.exports = {
    academicCourseParamsSchema,
    createAcademicCourseSchema,
    listAcademicCoursesSchema,
    updateAcademicCourseSchema
};
