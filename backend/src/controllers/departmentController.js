const {
    createDepartment,
    listDepartments,
    getDepartment,
    updateDepartment,
    deactivateDepartment,
    reactivateDepartment
} = require('../services/departmentService');

// Create a department.
const create = async (req, res, next) => {
    try {
        const result = await createDepartment(
            req.auth.userId,
            req.params.universityId,
            req.body
        );

        return res.status(201).json({
            success: true,
            message: 'Department created successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// List assigned departments.
const list = async (req, res, next) => {
    try {
        const departments = await listDepartments(
            req.auth.userId,
            req.params.universityId,
            req.query
        );

        return res.status(200).json({
            success: true,
            data: departments,
            pagination: {
                limit: Number(req.query.limit) || 50,
                offset: Number(req.query.offset) || 0
            }
        });
    } catch (error) {
        next(error);
    }
};

// Get one department.
const get = async (req, res, next) => {
    try {
        const department = await getDepartment(
            req.auth.userId,
            req.params.universityId,
            req.params.departmentId
        );

        if (!department) {
            return res.status(404).json({
                success: false,
                message: 'Department not found.'
            });
        }

        return res.status(200).json({
            success: true,
            data: department
        });
    } catch (error) {
        next(error);
    }
};

// Update a department.
const update = async (req, res, next) => {
    try {
        const result = await updateDepartment(
            req.auth.userId,
            req.params.universityId,
            req.params.departmentId,
            req.body
        );

        return res.status(200).json({
            success: true,
            message: 'Department updated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Deactivate a department.
const deactivate = async (req, res, next) => {
    try {
        const result = await deactivateDepartment(
            req.auth.userId,
            req.params.universityId,
            req.params.departmentId
        );

        return res.status(200).json({
            success: true,
            message: 'Department deactivated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Reactivate a department.
const reactivate = async (req, res, next) => {
    try {
        const result = await reactivateDepartment(
            req.auth.userId,
            req.params.universityId,
            req.params.departmentId
        );

        return res.status(200).json({
            success: true,
            message: 'Department reactivated successfully.',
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
