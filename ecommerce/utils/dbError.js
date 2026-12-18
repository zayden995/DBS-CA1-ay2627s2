// Turns an error raised by a database function into an HTTP response.
// Validation lives in the SQL functions; they raise exceptions with a
// readable message and a standard SQLSTATE, which decides the status code.
const STATUS_BY_SQLSTATE = {
  "23514": 400, // check_violation: invalid input
  "22P02": 400, // invalid_text_representation: e.g. "abc" given for a number
  "22003": 400, // numeric_value_out_of_range: number too large for INT
  "P0002": 404, // no_data_found: member / product / review not found
  "42501": 403, // insufficient_privilege: not purchased / not the owner
  "23505": 409, // unique_violation: already reviewed
};

const sendDbError = (res, err) => {
  const status = STATUS_BY_SQLSTATE[err.code];
  if (status) {
    return res.status(status).json({ success: false, message: err.message });
  }
  console.error(err);
  return res.status(500).json({ success: false, message: "Server error." });
};

module.exports = { sendDbError };
