const {
    createAcademicYear,
    listAcademicYears,
    getAcademicYear,
    updateAcademicYear
} = require('../services/academicYearService');

const create = async (req, res, next) => {
    try {
        const result = await createAcademicYear(
            req.auth.userId,
            req.params.universityId,
            req.body
        );

        return res.status(201).json({
            success: true,
            message: 'Academic year created successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const list = async (req, res, next) => {
    try {
        const result = await listAcademicYears(
            req.auth.userId,
            req.params.universityId
        );

        return res.status(200).json({
            success: true,
            message: 'Academic years retrieved successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const get = async (req, res, next) => {
    try {
        const result = await getAcademicYear(
            req.auth.userId,
            req.params.universityId,
            req.params.academicYearId
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Academic year not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic year retrieved successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const update = async (req, res, next) => {
    try {
        const result = await updateAcademicYear(
            req.auth.userId,
            req.params.universityId,
            req.params.academicYearId,
            req.body
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Academic year not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic year updated successfully.',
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
