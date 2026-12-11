const {
    createCurriculumVersion,
    listCurriculumVersions,
    getCurriculumVersion,
    updateCurriculumVersion,
    setCurrentCurriculumVersion
} = require('../services/curriculumVersionService');

// Create a curriculum version.
const create = async (req, res, next) => {
    try {
        const result = await createCurriculumVersion(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId,
            req.body
        );

        return res.status(201).json({
            success: true,
            message: 'Curriculum version created successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// List curriculum versions.
const list = async (req, res, next) => {
    try {
        const versions = await listCurriculumVersions(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId
        );

        return res.status(200).json({
            success: true,
            data: versions
        });
    } catch (error) {
        next(error);
    }
};

// Get one curriculum version.
const get = async (req, res, next) => {
    try {
        const version = await getCurriculumVersion(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId,
            req.params.curriculumVersionId
        );

        if (!version) {
            return res.status(404).json({
                success: false,
                message: 'Curriculum version not found.'
            });
        }

        return res.status(200).json({
            success: true,
            data: version
        });
    } catch (error) {
        next(error);
    }
};

// Update a curriculum version.
const update = async (req, res, next) => {
    try {
        const result = await updateCurriculumVersion(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId,
            req.params.curriculumVersionId,
            req.body
        );

        return res.status(200).json({
            success: true,
            message: 'Curriculum version updated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Set the current curriculum version.
const setCurrent = async (req, res, next) => {
    try {
        const result = await setCurrentCurriculumVersion(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId,
            req.params.curriculumVersionId
        );

        return res.status(200).json({
            success: true,
            message: 'Current curriculum version updated successfully.',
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
    update,
    setCurrent
};
