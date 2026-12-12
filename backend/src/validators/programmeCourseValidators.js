const Joi = require('joi');

const programmeCourseParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    programmeId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    curriculumVersionId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    programmeCourseId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .optional()
});

const addProgrammeCourseSchema = Joi.object({
    academicCourseId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    academicSemesterId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    studyLevel: Joi.number()
        .integer()
        .positive()
        .max(32767)
        .required(),

    isCompulsory: Joi.boolean()
        .required()
}).unknown(false);

const updateProgrammeCourseSchema = Joi.object({
    academicSemesterId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .optional(),

    studyLevel: Joi.number()
        .integer()
        .positive()
        .max(32767)
        .optional(),

    isCompulsory: Joi.boolean()
        .optional()
})
    .min(1)
    .unknown(false);

module.exports = {
    programmeCourseParamsSchema,
    addProgrammeCourseSchema,
    updateProgrammeCourseSchema
};
