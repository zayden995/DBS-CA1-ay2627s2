const { query } = require("../config/database");

// Each model function calls one database function; all validation and
// access control happen inside the database functions.

// parentCommentId is only given for a reply.
const createComment = async (memberId, reviewId, commentText, parentCommentId) => {
  const result = await query(
    "SELECT * FROM create_comment($1, $2, $3, $4)",
    [memberId, reviewId, commentText, parentCommentId]
  );
  return result.rows[0];
};

const getComments = async (memberId, reviewId) => {
  const result = await query("SELECT * FROM get_comments($1, $2)", [memberId, reviewId]);
  return result.rows;
};

const deleteComment = async (memberId, commentId) => {
  const result = await query("SELECT * FROM delete_comment($1, $2)", [memberId, commentId]);
  return result.rows[0];
};

module.exports = { createComment, getComments, deleteComment };
