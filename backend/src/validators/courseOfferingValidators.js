const Joi = require('joi');

const universityIdParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
}).unknown(false);

const courseOfferingParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    offeringId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
}).unknown(false);

const offeringAssociationParamsSchema = Joi.object({
    universityId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    offeringId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    associationId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
}).unknown(false);

const createCourseOfferingSchema = Joi.object({
    academicCourseId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    academicPeriodId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required(),

    offeringCode: Joi.string()
        .trim()
        .min(1)
        .max(80)
        .allow(null)
        .optional()
}).unknown(false);

const updateCourseOfferingSchema = Joi.object({
    offeringCode: Joi.string()
        .trim()
        .min(1)
        .max(80)
        .allow(null)
        .optional(),

    status: Joi.string()
        .valid('planned', 'active', 'completed', 'cancelled')
        .optional()
})
    .min(1)
    .unknown(false);

const addOfferingProgrammeSchema = Joi.object({
    curriculumVersionId: Joi.string()
        .guid({ version: ['uuidv4', 'uuidv5'] })
        .required()
}).unknown(false);

module.exports = {
    universityIdParamsSchema,
    courseOfferingParamsSchema,
    offeringAssociationParamsSchema,
    createCourseOfferingSchema,
    updateCourseOfferingSchema,
    addOfferingProgrammeSchema
};
