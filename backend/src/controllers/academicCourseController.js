const academicCourseService = require('../services/academicCourseService');

const createAcademicCourse = async (req, res, next) => {
    try {
        const result = await academicCourseService.createAcademicCourse(
            req.auth.userId,
            req.params.universityId,
            req.body
        );

        return res.status(201).json({
            success: true,
            message: 'Academic course created successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const listAcademicCourses = async (req, res, next) => {
    try {
        const result = await academicCourseService.listAcademicCourses(
            req.auth.userId,
            req.params.universityId,
            req.query
        );

        return res.status(200).json({
            success: true,
            message: 'Academic courses retrieved successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const getAcademicCourse = async (req, res, next) => {
    try {
        const result = await academicCourseService.getAcademicCourse(
            req.auth.userId,
            req.params.universityId,
            req.params.courseId
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Academic course not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic course retrieved successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const updateAcademicCourse = async (req, res, next) => {
    try {
        const result = await academicCourseService.updateAcademicCourse(
            req.auth.userId,
            req.params.universityId,
            req.params.courseId,
            req.body
        );

        return res.status(200).json({
            success: true,
            message: 'Academic course updated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const deactivateAcademicCourse = async (req, res, next) => {
    try {
        const result = await academicCourseService.deactivateAcademicCourse(
            req.auth.userId,
            req.params.universityId,
            req.params.courseId
        );

        return res.status(200).json({
            success: true,
            message: 'Academic course deactivated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const reactivateAcademicCourse = async (req, res, next) => {
    try {
        const result = await academicCourseService.reactivateAcademicCourse(
            req.auth.userId,
            req.params.universityId,
            req.params.courseId
        );

        return res.status(200).json({
            success: true,
            message: 'Academic course reactivated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

module.exports = {
    createAcademicCourse,
    listAcademicCourses,
    getAcademicCourse,
    updateAcademicCourse,
    deactivateAcademicCourse,
    reactivateAcademicCourse
};