// Delete Review page.
// The member comes from the login token on the server; the ownership check and
// error messages come from the delete_review database function, which also
// removes the comments on the review.

document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;

  // Prefill from the review chosen with "Delete" on the My Reviews page.
  const reviewId = localStorage.getItem("selectedReviewId");
  if (reviewId) {
    document.getElementById("reviewId").value = reviewId;
  }

  document.getElementById("deleteReviewForm").addEventListener("submit", deleteReview);
});

// Empty fields are sent as null so the database reports them as missing.
function valueOrNull(id) {
  const value = document.getElementById(id).value.trim();
  return value === "" ? null : value;
}

async function deleteReview(event) {
  event.preventDefault();
  const token = localStorage.getItem("token");
  const button = document.getElementById("deleteBtn");
  button.disabled = true;

  try {
    const res = await fetch("/api/review/delete", {
      method: "DELETE",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({ reviewId: valueOrNull("reviewId") }),
    });
    const data = await res.json();

    if (res.status === 401) {
      return logout();
    }
    if (data.success) {
      const { deletedReviewId, deletedCommentCount } = data.deleted;
      const count = Number(deletedCommentCount);
      const comments = count > 0 ? `, along with ${count} comment${count !== 1 ? "s" : ""}` : "";
      showMessage(`Review ${deletedReviewId} deleted${comments}.`, "success");
      document.getElementById("reviewId").value = "";
      localStorage.removeItem("selectedReviewId");
    } else {
      showMessage(data.message, "error");
    }
  } catch (err) {
    showMessage("Could not reach the server. Please try again.", "error");
  } finally {
    button.disabled = false;
  }
}

function showMessage(msg, type) {
  const el = document.getElementById("message");
  el.textContent = msg;
  el.className = `message ${type}`;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}
