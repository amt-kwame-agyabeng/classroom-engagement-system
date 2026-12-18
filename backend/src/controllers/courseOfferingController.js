const courseOfferingService = require('../services/courseOfferingService');

const createCourseOffering = async (req, res, next) => {
    try {
        const result = await courseOfferingService.createCourseOffering(
            req.auth.userId,
            req.params.universityId,
            req.body
        );

        return res.status(201).json({
            success: true,
            message: 'Course offering created successfully',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const listCourseOfferings = async (req, res, next) => {
    try {
        const result = await courseOfferingService.listCourseOfferings(
            req.auth.userId,
            req.params.universityId
        );

        return res.status(200).json({
            success: true,
            message: 'Course offerings retrieved successfully',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const getCourseOffering = async (req, res, next) => {
    try {
        const result = await courseOfferingService.getCourseOffering(
            req.auth.userId,
            req.params.universityId,
            req.params.offeringId
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Course offering not found'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Course offering retrieved successfully',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const updateCourseOffering = async (req, res, next) => {
    try {
        const result = await courseOfferingService.updateCourseOffering(
            req.auth.userId,
            req.params.universityId,
            req.params.offeringId,
            req.body
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Course offering not found'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Course offering updated successfully',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const addOfferingProgramme = async (req, res, next) => {
    try {
        const result = await courseOfferingService.addOfferingProgramme(
            req.auth.userId,
            req.params.universityId,
            req.params.offeringId,
            req.body.curriculumVersionId
        );

        return res.status(201).json({
            success: true,
            message: 'Curriculum association added successfully',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const listOfferingProgrammes = async (req, res, next) => {
    try {
        const result = await courseOfferingService.listOfferingProgrammes(
            req.auth.userId,
            req.params.universityId,
            req.params.offeringId
        );

        return res.status(200).json({
            success: true,
            message: 'Offering curriculum associations retrieved successfully',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

const removeOfferingProgramme = async (req, res, next) => {
    try {
        const result = await courseOfferingService.removeOfferingProgramme(
            req.auth.userId,
            req.params.universityId,
            req.params.offeringId,
            req.params.associationId
        );

        if (!result) {
            return res.status(404).json({
                success: false,
                message: 'Curriculum association not found for this course offering'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Curriculum association removed successfully',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

module.exports = {
    createCourseOffering,
    listCourseOfferings,
    getCourseOffering,
    updateCourseOffering,
    addOfferingProgramme,
    listOfferingProgrammes,
    removeOfferingProgramme
};
