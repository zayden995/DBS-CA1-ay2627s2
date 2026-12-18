// Retrieve All My Reviews page.
// Lists the logged-in member's reviews from the get_reviews database function.

document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;
  loadReviews();
});

async function loadReviews() {
  const token = localStorage.getItem("token");
  try {
    const res = await fetch("/api/review/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();
    if (res.status === 401) {
      return logout();
    }
    if (data.success) {
      renderReviews(data.reviews);
    } else {
      document.getElementById("reviewCount").textContent = "";
      showError(data.message);
    }
  } catch (err) {
    document.getElementById("reviewCount").textContent = "";
    showError("Failed to load reviews. Please try again.");
  }
}

function renderReviews(reviews) {
  const list = document.getElementById("reviewList");
  document.getElementById("reviewCount").textContent =
    `You have ${reviews.length} review${reviews.length !== 1 ? "s" : ""}`;

  if (reviews.length === 0) {
    list.innerHTML = `
      <div class="no-results">
        <div class="no-results-icon">✍️</div>
        <h3>No reviews yet</h3>
        <p>Pick a product you have received and click "Write a Review".</p>
      </div>`;
    return;
  }

  list.innerHTML = reviews.map((r) => `
    <div class="review-card">
      <h2 class="review-id">Review ID: ${r.reviewId}</h2>
      <div class="review-field"><span class="label">Product Name:</span> ${escapeHtml(r.productName)}</div>
      <div class="review-field"><span class="label">Rating:</span>
        <span class="stars" title="${r.rating} out of 5">${"★".repeat(r.rating)}</span>
      </div>
      <div class="review-field"><span class="label">Review Text:</span> <span class="review-text">${escapeHtml(r.reviewText)}</span></div>
      <div class="review-field review-date"><span class="label">Last Updated:</span> ${formatDate(r.updatedAt)}</div>
      <div class="review-actions">
        <button class="btn-primary" onclick="goTo('/review/update', ${r.reviewId})">Update</button>
        <button class="btn-secondary" onclick="goTo('/review/delete', ${r.reviewId})">Delete</button>
      </div>
    </div>`).join("");
}

// The update and delete pages read the chosen review from localStorage.
function goTo(page, reviewId) {
  localStorage.setItem("selectedReviewId", reviewId);
  window.location.href = page;
}

// Same format as the brief, e.g. 4/3/2026, 4:30:16 PM
function formatDate(value) {
  return new Date(value).toLocaleString("en-US");
}

// Review text is written by members, so it is escaped before display.
function escapeHtml(text) {
  const div = document.createElement("div");
  div.textContent = text ?? "";
  return div.innerHTML;
}

function showError(msg) {
  const el = document.getElementById("message");
  el.textContent = msg;
  el.className = "message error";
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}
