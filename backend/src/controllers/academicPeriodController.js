const {
    createAcademicPeriod,
    listAcademicPeriods,
    getAcademicPeriod,
    updateAcademicPeriod
} = require('../services/academicPeriodService');

const create = async (req, res, next) => {
    try {
        const result = await createAcademicPeriod(
            req.auth.userId,
            req.params.universityId,
            req.body
        );

        return res.status(201).json({
            success: true,
            message: 'Academic period created successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const list = async (req, res, next) => {
    try {
        const result = await listAcademicPeriods(
            req.auth.userId,
            req.params.universityId
        );

        return res.status(200).json({
            success: true,
            message: 'Academic periods retrieved successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const get = async (req, res, next) => {
    try {
        const result = await getAcademicPeriod(
            req.auth.userId,
            req.params.universityId,
            req.params.academicPeriodId
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Academic period not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic period retrieved successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const update = async (req, res, next) => {
    try {
        const result = await updateAcademicPeriod(
            req.auth.userId,
            req.params.universityId,
            req.params.academicPeriodId,
            req.body
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Academic period not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic period updated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

module.exports = {
    create,
    list,
    get,
    update
};
