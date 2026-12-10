const {
    createAcademicProgramme,
    listAcademicProgrammes,
    getAcademicProgramme,
    updateAcademicProgramme,
    deactivateAcademicProgramme,
    reactivateAcademicProgramme,
    archiveAcademicProgramme
} = require('../services/programmeService');

// Create an academic programme.
const create = async (req, res, next) => {
    try {
        const result = await createAcademicProgramme(
            req.auth.userId,
            req.params.universityId,
            req.body
        );

        return res.status(201).json({
            success: true,
            message: 'Academic programme created successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// List academic programmes.
const list = async (req, res, next) => {
    try {
        const programmes = await listAcademicProgrammes(
            req.auth.userId,
            req.params.universityId,
            req.query
        );

        return res.status(200).json({
            success: true,
            data: programmes
        });
    } catch (error) {
        next(error);
    }
};

// Get one academic programme.
const get = async (req, res, next) => {
    try {
        const programme = await getAcademicProgramme(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId
        );

        if (!programme) {
            return res.status(404).json({
                success: false,
                message: 'Academic programme not found.'
            });
        }

        return res.status(200).json({
            success: true,
            data: programme
        });
    } catch (error) {
        next(error);
    }
};

// Update an academic programme.
const update = async (req, res, next) => {
    try {
        const result = await updateAcademicProgramme(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId,
            req.body
        );

        if (!result.programmeId) {
            return res.status(404).json({
                success: false,
                message: 'Academic programme not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic programme updated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Deactivate an academic programme.
const deactivate = async (req, res, next) => {
    try {
        const result = await deactivateAcademicProgramme(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId
        );

        if (!result.programmeId) {
            return res.status(404).json({
                success: false,
                message: 'Academic programme not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic programme deactivated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Reactivate an academic programme.
const reactivate = async (req, res, next) => {
    try {
        const result = await reactivateAcademicProgramme(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId
        );

        if (!result.programmeId) {
            return res.status(404).json({
                success: false,
                message: 'Academic programme not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic programme reactivated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Archive an academic programme.
const archive = async (req, res, next) => {
    try {
        const result = await archiveAcademicProgramme(
            req.auth.userId,
            req.params.universityId,
            req.params.programmeId
        );

        if (!result.programmeId) {
            return res.status(404).json({
                success: false,
                message: 'Academic programme not found.'
            });
        }

        return res.status(200).json({
            success: true,
            message: 'Academic programme archived successfully.',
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
    deactivate,
    reactivate,
    archive
};