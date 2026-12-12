const programmeCourseService = require('../services/programmeCourseService');

const addProgrammeCourse = async (req, res, next) => {
    try {
        const result = await programmeCourseService.addProgrammeCourse(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId,
            req.params.curriculumVersionId,
            req.body
        );

        res.status(201).json({
            success: true,
            message: 'Course added to curriculum successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const listProgrammeCourses = async (req, res, next) => {
    try {
        const result = await programmeCourseService.listProgrammeCourses(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId,
            req.params.curriculumVersionId
        );

        res.status(200).json({
            success: true,
            message: 'Programme courses retrieved successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const getProgrammeCourse = async (req, res, next) => {
    try {
        const result = await programmeCourseService.getProgrammeCourse(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId,
            req.params.curriculumVersionId,
            req.params.programmeCourseId
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Programme course not found.'
            });
        }

        res.status(200).json({
            success: true,
            message: 'Programme course retrieved successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const updateProgrammeCourse = async (req, res, next) => {
    try {
        const result = await programmeCourseService.updateProgrammeCourse(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId,
            req.params.curriculumVersionId,
            req.params.programmeCourseId,
            req.body
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Programme course not found.'
            });
        }

        res.status(200).json({
            success: true,
            message: 'Programme course updated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const removeProgrammeCourse = async (req, res, next) => {
    try {
        const result = await programmeCourseService.removeProgrammeCourse(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId,
            req.params.curriculumVersionId,
            req.params.programmeCourseId
        );

        res.status(200).json({
            success: true,
            message: 'Programme course removed successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

module.exports = {
    addProgrammeCourse,
    listProgrammeCourses,
    getProgrammeCourse,
    updateProgrammeCourse,
    removeProgrammeCourse
};