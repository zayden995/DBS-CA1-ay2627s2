const commentModel = require("../models/commentModel");
const { sendDbError } = require("../utils/dbError");

// The member is always the logged-in user from the JWT (req.user.id),
// never a value from the form, so members cannot act for each other.

const createComment = async (req, res) => {
  try {
    const { reviewId, commentText, parentCommentId } = req.body;
    const comment = await commentModel.createComment(req.user.id, reviewId, commentText, parentCommentId);
    res.status(201).json({ success: true, message: "Comment created.", comment });
  } catch (err) {
    sendDbError(res, err);
  }
};

const getComments = async (req, res) => {
  try {
    const comments = await commentModel.getComments(req.user.id, req.params.reviewId);
    res.json({ success: true, comments });
  } catch (err) {
    sendDbError(res, err);
  }
};

const deleteComment = async (req, res) => {
  try {
    const { commentId } = req.body;
    const deleted = await commentModel.deleteComment(req.user.id, commentId);
    res.json({ success: true, message: "Comment deleted.", deleted });
  } catch (err) {
    sendDbError(res, err);
  }
};

module.exports = { createComment, getComments, deleteComment };
