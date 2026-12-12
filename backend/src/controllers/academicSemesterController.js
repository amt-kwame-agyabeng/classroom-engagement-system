const {
    createAcademicSemester,
    listAcademicSemesters,
    getAcademicSemester,
    updateAcademicSemester
} = require('../services/academicSemesterService');

const create = async (req, res, next) => {
    try {
        const result = await createAcademicSemester(
            req.auth.userId,
            req.params.universityId,
            req.body
        );

        return res.status(201).json({
            success: true,
            message: 'Academic semester created successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const list = async (req, res, next) => {
    try {
        const result = await listAcademicSemesters(
            req.auth.userId,
            req.params.universityId
        );

        return res.status(200).json({
            success: true,
            message: 'Academic semesters retrieved successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const get = async (req, res, next) => {
    try {
        const result = await getAcademicSemester(
            req.auth.userId,
            req.params.universityId,
            req.params.semesterId
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Academic semester not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic semester retrieved successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const update = async (req, res, next) => {
    try {
        const result = await updateAcademicSemester(
            req.auth.userId,
            req.params.universityId,
            req.params.semesterId,
            req.body
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Academic semester not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic semester updated successfully.',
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
