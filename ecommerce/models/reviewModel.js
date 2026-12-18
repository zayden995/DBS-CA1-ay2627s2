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

module.exports = { createReview, getReviews };
