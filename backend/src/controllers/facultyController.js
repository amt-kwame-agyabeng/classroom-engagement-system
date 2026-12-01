const {
    createFaculty,
    listFaculties,
    getFaculty,
    updateFaculty,
    deactivateFaculty,
    reactivateFaculty
} = require('../services/facultyService');

// Create a faculty.
const create = async (req, res, next) => {
    try {
        const result = await createFaculty(
            req.auth.userId,
            req.params.universityId,
            req.body
        );

        return res.status(201).json({
            success: true,
            message: 'Faculty created successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// List faculties.
const list = async (req, res, next) => {
    try {
        const faculties = await listFaculties(
            req.auth.userId,
            req.params.universityId,
            req.query
        );

        return res.status(200).json({
            success: true,
            data: faculties,
            pagination: {
                limit: Number(req.query.limit) || 50,
                offset: Number(req.query.offset) || 0
            }
        });
    } catch (error) {
        next(error);
    }
};

// Get one faculty.
const get = async (req, res, next) => {
    try {
        const faculty = await getFaculty(
            req.auth.userId,
            req.params.universityId,
            req.params.facultyId
        );

        if (!faculty) {
            return res.status(404).json({
                success: false,
                message: 'Faculty not found.'
            });
        }

        return res.status(200).json({
            success: true,
            data: faculty
        });
    } catch (error) {
        next(error);
    }
};

// Update a faculty.
const update = async (req, res, next) => {
    try {
        const result = await updateFaculty(
            req.auth.userId,
            req.params.universityId,
            req.params.facultyId,
            req.body
        );

        return res.status(200).json({
            success: true,
            message: 'Faculty updated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Deactivate a faculty.
const deactivate = async (req, res, next) => {
    try {
        const result = await deactivateFaculty(
            req.auth.userId,
            req.params.universityId,
            req.params.facultyId
        );

        return res.status(200).json({
            success: true,
            message: 'Faculty deactivated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Reactivate a faculty.
const reactivate = async (req, res, next) => {
    try {
        const result = await reactivateFaculty(
            req.auth.userId,
            req.params.universityId,
            req.params.facultyId
        );

        return res.status(200).json({
            success: true,
            message: 'Faculty reactivated successfully.',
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
    reactivate
};
