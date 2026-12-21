const { query } = require("../config/database");

// Each model function calls one database function; all validation and
// access control happen inside the database functions.

const createReview = async (memberId, productId, rating, reviewText) => {
  const result = await query(
    "SELECT * FROM create_review($1, $2, $3, $4)",
    [memberId, productId, rating, reviewText]
  );
  return result.rows[0];
};

const getReviews = async (memberId) => {
  const result = await query("SELECT * FROM get_reviews($1)", [memberId]);
  return result.rows;
};

const updateReview = async (memberId, reviewId, rating, reviewText) => {
  const result = await query(
    "SELECT * FROM update_review($1, $2, $3, $4)",
    [memberId, reviewId, rating, reviewText]
  );
  return result.rows[0];
};

const deleteReview = async (memberId, reviewId) => {
  const result = await query("SELECT * FROM delete_review($1, $2)", [memberId, reviewId]);
  return result.rows[0];
};

module.exports = { createReview, getReviews, updateReview, deleteReview };
