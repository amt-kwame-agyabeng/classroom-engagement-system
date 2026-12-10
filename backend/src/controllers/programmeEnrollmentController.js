
const {
    createProgrammeEnrollment,
    listProgrammeEnrollments,
    getProgrammeEnrollment,
    updateProgrammeEnrollmentStatus,
    changeProgrammeEnrollmentCurriculum,
    getProgrammeEnrollmentCurriculumHistory
} = require('../services/programmeEnrollmentService');

// Create a programme enrolment.
const create = async (req, res, next) => {
    try {
        const result = await createProgrammeEnrollment(
            req.auth.userId,
            req.params.universityId,
            req.body
        );

        return res.status(201).json({
            success: true,
            message: 'Programme enrolment created successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// List programme enrolments.
const list = async (req, res, next) => {
    try {
        const enrolments = await listProgrammeEnrollments(
            req.auth.userId,
            req.params.universityId,
            req.query
        );

        return res.status(200).json({
            success: true,
            data: enrolments
        });
    } catch (error) {
        next(error);
    }
};

// Get one programme enrolment.
const get = async (req, res, next) => {
    try {
        const enrolment = await getProgrammeEnrollment(
            req.auth.userId,
            req.params.universityId,
            req.params.enrollmentId
        );

        if (!enrolment) {
            return res.status(404).json({
                success: false,
                message: 'Programme enrolment not found.'
            });
        }

        return res.status(200).json({
            success: true,
            data: enrolment
        });
    } catch (error) {
        next(error);
    }
};

// Update programme enrolment status.
const updateStatus = async (req, res, next) => {
    try {
        const result = await updateProgrammeEnrollmentStatus(
            req.auth.userId,
            req.params.universityId,
            req.params.enrollmentId,
            req.body
        );

        return res.status(200).json({
            success: true,
            message: 'Programme enrolment status updated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Change the curriculum version.
const changeCurriculum = async (req, res, next) => {
    try {
        const result = await changeProgrammeEnrollmentCurriculum(
            req.auth.userId,
            req.params.universityId,
            req.params.enrollmentId,
            req.body
        );

        return res.status(200).json({
            success: true,
            message: 'Programme enrolment curriculum updated successfully.',
            data: result
        });
    } catch (error) {
        next(error);
    }
};

// Get curriculum change history.
const getCurriculumHistory = async (req, res, next) => {
    try {
        const history = await getProgrammeEnrollmentCurriculumHistory(
            req.auth.userId,
            req.params.universityId,
            req.params.enrollmentId
        );

        return res.status(200).json({
            success: true,
            data: history
        });
    } catch (error) {
        next(error);
    }
};

module.exports = {
    create,
    list,
    get,
    updateStatus,
    changeCurriculum,
    getCurriculumHistory
};
