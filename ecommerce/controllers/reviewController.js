const reviewModel = require("../models/reviewModel");
const { sendDbError } = require("../utils/dbError");

// The member is always the logged-in user from the JWT (req.user.id),
// never a value from the form, so members cannot act for each other.

const createReview = async (req, res) => {
  try {
    const { productId, rating, reviewText } = req.body;
    const review = await reviewModel.createReview(req.user.id, productId, rating, reviewText);
    res.status(201).json({ success: true, message: "Review created.", review });
  } catch (err) {
    sendDbError(res, err);
  }
};

const getReviews = async (req, res) => {
  try {
    const reviews = await reviewModel.getReviews(req.user.id);
    res.json({ success: true, reviews });
  } catch (err) {
    sendDbError(res, err);
  }
};

const updateReview = async (req, res) => {
  try {
    const { reviewId, rating, reviewText } = req.body;
    const review = await reviewModel.updateReview(req.user.id, reviewId, rating, reviewText);
    res.json({ success: true, message: "Review updated.", review });
  } catch (err) {
    sendDbError(res, err);
  }
};

const deleteReview = async (req, res) => {
  try {
    const { reviewId } = req.body;
    const deleted = await reviewModel.deleteReview(req.user.id, reviewId);
    res.json({ success: true, message: "Review deleted.", deleted });
  } catch (err) {
    sendDbError(res, err);
  }
};

module.exports = { createReview, getReviews, updateReview, deleteReview };
