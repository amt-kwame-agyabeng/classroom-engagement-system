const Joi = require('joi');

const academicPeriodParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    academicPeriodId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
});

const createAcademicPeriodSchema = Joi.object({
    academicYearId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    academicSemesterId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    startDate: Joi.date()
        .iso()
        .raw()
        .required(),

    endDate: Joi.date()
        .iso()
        .raw()
        .greater(Joi.ref('startDate'))
        .required()
        .messages({
            'date.greater': 'End date must be later than start date.'
        }),

    status: Joi.string()
        .valid('upcoming', 'active', 'completed', 'cancelled')
        .default('upcoming')
}).unknown(false);

const updateAcademicPeriodSchema = Joi.object({
    academicYearId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .optional(),

    academicSemesterId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .optional(),

    startDate: Joi.date()
        .iso()
        .raw()
        .optional(),

    endDate: Joi.date()
        .iso()
        .raw()
        .optional(),

    status: Joi.string()
        .valid('upcoming', 'active', 'completed', 'cancelled')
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
    academicPeriodParamsSchema,
    createAcademicPeriodSchema,
    updateAcademicPeriodSchema
};
