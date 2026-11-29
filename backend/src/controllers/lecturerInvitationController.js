const {
    createLecturerInvitation,
    acceptLecturerInvitation
} = require('../services/lecturerInvitationService');

const createInvitation = async (req, res, next) => {
    try {
        const result = await createLecturerInvitation({
            userId: req.auth.userId,
            universityId: req.params.universityId,
            email: req.body.email,
            staffId: req.body.staffId,
            departmentId: req.body.departmentId || null
        });

        return res.status(201).json({
            success: true,
            message: 'Lecturer invitation created and email queued successfully.',
            data: result
        });
    } catch (error) {
        return next(error);
    }
};

const acceptInvitation = async (req, res, next) => {
    try {
        const result = await acceptLecturerInvitation({
            userId: req.auth.userId,
            token: req.body.token
        });

        return res.status(200).json({
            success: true,
            message: 'Lecturer invitation accepted successfully.',
            data: result
        });
    } catch (error) {
        return next(error);
    }
};

module.exports = {
    createInvitation,
    acceptInvitation
};
