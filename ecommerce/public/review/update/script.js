// Update Review page.
// The member comes from the login token on the server; validation and error
// messages come from the update_review database function.

document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;

  // Prefill from the review chosen with "Update" on the My Reviews page.
  const reviewId = localStorage.getItem("selectedReviewId");
  if (reviewId) {
    document.getElementById("reviewId").value = reviewId;
  }

  document.getElementById("updateReviewForm").addEventListener("submit", updateReview);
});

// Empty fields are sent as null so the database reports them as missing.
function valueOrNull(id) {
  const value = document.getElementById(id).value.trim();
  return value === "" ? null : value;
}

async function updateReview(event) {
  event.preventDefault();
  const token = localStorage.getItem("token");
  const button = document.getElementById("updateBtn");
  button.disabled = true;

  try {
    const res = await fetch("/api/review/update", {
      method: "PUT",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({
        reviewId: valueOrNull("reviewId"),
        rating: valueOrNull("rating"),
        reviewText: valueOrNull("reviewText"),
      }),
    });
    const data = await res.json();

    if (res.status === 401) {
      return logout();
    }
    if (data.success) {
      showMessage(`Review ${data.review.id} updated. View it under My Reviews.`, "success");
      document.getElementById("rating").value = "";
      document.getElementById("reviewText").value = "";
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
