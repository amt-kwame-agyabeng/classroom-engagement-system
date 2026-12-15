const Joi = require('joi');

const academicYearParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    academicYearId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

const createAcademicYearSchema = Joi.object({
    name: Joi.string()
        .trim()
        .min(1)
        .max(50)
        .required()
        .messages({
            'any.required': 'Academic year name is required.',
            'string.empty': 'Academic year name cannot be empty.'
        }),

    startDate: Joi.date()
        .iso()
        .raw()
        .required()
        .messages({
            'any.required': 'Academic year start date is required.'
        }),

    endDate: Joi.date()
        .iso()
        .raw()
        .greater(Joi.ref('startDate'))
        .required()
        .messages({
            'any.required': 'Academic year end date is required.',
            'date.greater': 'End date must be later than start date.'
        }),

    isCurrent: Joi.boolean()
        .required()
        .messages({
            'any.required': 'Current academic year status is required.'
        })
}).unknown(false);

const updateAcademicYearSchema = Joi.object({
    name: Joi.string()
        .trim()
        .min(1)
        .max(50)
        .optional(),

    startDate: Joi.date()
        .iso()
        .raw()
        .optional(),

    endDate: Joi.date()
        .iso()
        .raw()
        .optional(),

    isCurrent: Joi.boolean()
        .optional()
})
    .min(1)
    .unknown(false)
    .custom((value, helpers) => {
        if (
            value.startDate !== undefined &&
            value.endDate !== undefined &&
            new Date(value.endDate) <= new Date(value.startDate)
        ) {
            return helpers.error('date.range');
        }

        return value;
    })
    .messages({
        'date.range': 'End date must be later than start date.'
    });

module.exports = {
    academicYearParamsSchema,
    createAcademicYearSchema,
    updateAcademicYearSchema
};
