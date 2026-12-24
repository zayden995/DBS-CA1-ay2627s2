let allProducts = [];

document.addEventListener("DOMContentLoaded", () => {
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;

  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }

  // /product/retrieve shows the grid; /product/retrieve?id=<id> one product.
  const productId = new URLSearchParams(window.location.search).get("id");
  if (productId === null) {
    loadProducts();
  } else {
    loadProduct(productId);
  }
});

async function loadProducts() {
  const token = localStorage.getItem("token");
  try {
    const res = await fetch("/api/product/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();
    if (data.success) {
      allProducts = data.products;
      renderProducts(allProducts);
    } else {
      showError(data.message);
    }
  } catch (err) {
    showError("Failed to load products. Please try again.");
  }
}

function renderProducts(products) {
  const grid = document.getElementById("productGrid");
  const countEl = document.getElementById("productCount");

  countEl.textContent = `Showing ${products.length} product${products.length !== 1 ? "s" : ""}`;

  if (products.length === 0) {
    grid.innerHTML = `
      <div class="no-results">
        <div class="no-results-icon">🔍</div>
        <h3>No products found</h3>
        <p>Try adjusting your search or filter.</p>
      </div>`;
    return;
  }

  grid.innerHTML = products.map((p) => {
    const stockClass = p.stockQuantity === 0 ? "out" : p.stockQuantity < 20 ? "low" : "";
    const stockLabel = p.stockQuantity === 0 ? "Out of Stock" : `${p.stockQuantity} in stock`;
    return `
      <div class="product-card">
        <div class="product-image-wrapper">
          <div class="product-image-placeholder">🍶</div>
          <span class="product-type-badge">${p.productType || "Bottle"}</span>
        </div>
        <div class="product-body">
          <div class="product-name">${p.name}</div>
          <div class="product-description">${p.description || "No description available."}</div>
          <div class="product-country">🌏 Made in ${p.country || "N/A"}</div>
          <div class="product-meta">
            <span class="product-price">S$${parseFloat(p.unitPrice).toFixed(2)}</span>
            <span class="product-stock ${stockClass}">${stockLabel}</span>
          </div>
          <button class="btn-view" onclick="viewReviews(${p.id})">💬 View Reviews</button>
          <button class="btn-review" onclick="goToReview(${p.id}, '${encodeURIComponent(p.name)}')">
            ✍️ Write a Review
          </button>
        </div>
      </div>`;
  }).join("");
}

function filterProducts() {
  const search = document.getElementById("searchInput").value.toLowerCase();
  const category = document.getElementById("categoryFilter").value;
  const sort = document.getElementById("sortFilter").value;

  let filtered = allProducts.filter((p) => {
    const matchSearch =
      p.name.toLowerCase().includes(search) ||
      (p.description && p.description.toLowerCase().includes(search));
    const matchCategory = !category || p.productType === category;
    return matchSearch && matchCategory;
  });

  if (sort === "price-asc") filtered.sort((a, b) => a.unitPrice - b.unitPrice);
  else if (sort === "price-desc") filtered.sort((a, b) => b.unitPrice - a.unitPrice);
  else if (sort === "name-asc") filtered.sort((a, b) => a.name.localeCompare(b.name));

  renderProducts(filtered);
}

function goToReview(productId, productName) {
  localStorage.setItem("selectedProductId", productId);
  localStorage.setItem("selectedProductName", decodeURIComponent(productName));
  window.location.href = "/review/create";
}

function viewReviews(productId) {
  window.location.href = `/product/retrieve?id=${productId}`;
}

// ---------------- Single product, reviews and comments ----------------

// Replies deeper than this keep the same indent, so the text stays readable.
const MAX_INDENT = 6;

async function loadProduct(productId) {
  document.getElementById("gridView").classList.add("hidden");
  document.getElementById("productView").classList.remove("hidden");
  document.getElementById("pageTitle").textContent = "Retrieve Single Product";
  document.getElementById("pageSubtitle").textContent = "";

  try {
    const data = await callApi(`/api/product/retrieve/${encodeURIComponent(productId)}`);
    if (!data.success || !data.product) {
      return showError(data.message || "Product not found.");
    }
    document.title = `${data.product.name} – HydroMax Shop`;
    document.getElementById("pageSubtitle").textContent = data.product.name;
    renderProduct(data.product, data.reviews);
    data.reviews.forEach((r) => loadComments(r.id));
  } catch (err) {
    showError("Failed to load the product. Please try again.");
  }
}

function renderProduct(p, reviews) {
  const reviewCards = reviews.map((r) => `
    <div class="review-card">
      <h3 class="review-member">Member Username: ${escapeHtml(r.memberUsername)}</h3>
      <div class="review-field"><span class="label">Rating:</span>
        <span class="stars" title="${r.rating} out of 5">${"★".repeat(r.rating)}</span>
      </div>
      <div class="review-field"><span class="label">Review Text:</span> <span class="review-text">${escapeHtml(r.reviewText)}</span></div>
      <div class="review-field review-date"><span class="label">Last Updated:</span> ${formatDate(r.updatedAt)}</div>
      <div class="comments-box">
        <h4 class="comments-title" id="commentCount-${r.id}">Comments</h4>
        <div class="message hidden" id="commentMessage-${r.id}"></div>
        <div id="commentList-${r.id}"></div>
        <div class="comment-form">
          <textarea class="comment-input" id="commentText-${r.id}" rows="1" placeholder="Write a comment..." aria-label="Write a comment"></textarea>
          <button class="btn-comment" onclick="window.createComment(${r.id})">Comment</button>
        </div>
      </div>
    </div>`).join("");

  document.getElementById("productDetail").innerHTML = `
    <div class="table-wrapper">
      <table class="product-table">
        <thead>
          <tr>
            <th>Name</th><th>Description</th><th>Unit Price</th><th>Country</th>
            <th>Product Type</th><th>Image</th><th>Manufactured On</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td>${escapeHtml(p.name)}</td>
            <td>${escapeHtml(p.description)}</td>
            <td>S$${parseFloat(p.unitPrice).toFixed(2)}</td>
            <td>${escapeHtml(p.country)}</td>
            <td>${escapeHtml(p.productType)}</td>
            <td class="table-image">🍶</td>
            <td>${p.manufacturedOn ? formatDate(p.manufacturedOn) : ""}</td>
          </tr>
        </tbody>
      </table>
    </div>
    <h2 class="section-title">Reviews For This Product</h2>
    <div class="review-list">
      ${reviewCards || `<div class="no-results"><h3>No reviews for this product yet</h3></div>`}
    </div>`;
}

async function loadComments(reviewId) {
  try {
    const data = await callApi(`/api/comment/retrieve/${reviewId}`);
    if (data.success) {
      renderComments(reviewId, data.comments);
    } else {
      showCommentMessage(reviewId, data.message, "error");
    }
  } catch (err) {
    showCommentMessage(reviewId, "Failed to load comments. Please try again.", "error");
  }
}

// get_comments returns each reply directly under its parent, with its depth,
// so the list is drawn in the order received and only needs indenting.
function renderComments(reviewId, comments) {
  const activeCount = comments.filter((c) => !c.isDeleted).length;
  document.getElementById(`commentCount-${reviewId}`).textContent = `Comments (${activeCount})`;

  const usernames = new Map(comments.map((c) => [c.commentId, c.username]));
  document.getElementById(`commentList-${reviewId}`).innerHTML =
    comments.map((c) => renderComment(reviewId, c, usernames.get(c.parentCommentId))).join("") ||
    `<p class="no-comments">No comments yet.</p>`;
}

function renderComment(reviewId, c, parentUsername) {
  const indent = `style="--depth: ${Math.min(c.depth, MAX_INDENT)}"`;

  // A deleted comment only holds the place of its replies.
  if (c.isDeleted) {
    return `
      <div class="comment deleted" ${indent}>
        <div class="comment-text">${escapeHtml(c.commentText)}</div>
      </div>`;
  }

  // Past the last indent level, say who is being answered.
  const replyingTo = c.depth > MAX_INDENT
    ? ` · replying to ${parentUsername ? escapeHtml(parentUsername) : "a deleted comment"}`
    : "";

  return `
    <div class="comment ${c.depth > 0 ? "reply" : ""}" ${indent}>
      <div class="comment-head"><strong>${escapeHtml(c.username)}</strong> · ${formatDate(c.createdAt)}${replyingTo}</div>
      <div class="comment-text">${escapeHtml(c.commentText)}</div>
      <button class="btn-link" id="replyToggle-${c.commentId}" onclick="toggleReply(${c.commentId})">Reply</button>
      ${c.isOwn ? `<button class="btn-link danger" onclick="deleteComment(${reviewId}, ${c.commentId})">Delete</button>` : ""}
      <div class="comment-form hidden" id="replyForm-${c.commentId}">
        <textarea class="comment-input" id="replyText-${c.commentId}" rows="1" placeholder="Write a reply..." aria-label="Write a reply"></textarea>
        <button class="btn-comment" onclick="window.createComment(${reviewId}, ${c.commentId})">Reply</button>
      </div>
    </div>`;
}

function toggleReply(commentId) {
  const isHidden = document.getElementById(`replyForm-${commentId}`).classList.toggle("hidden");
  document.getElementById(`replyToggle-${commentId}`).textContent = isHidden ? "Reply" : "Cancel";
  if (!isHidden) document.getElementById(`replyText-${commentId}`).focus();
}

// Creates a comment on the review, or a reply when parentCommentId is given.
// The text is not checked here: create_comment validates it and its error
// message is shown.
// Buttons must call window.createComment: inside onclick="...", the plain name
// means the browser's built-in document.createComment.
async function createComment(reviewId, parentCommentId = null) {
  const input = document.getElementById(
    parentCommentId === null ? `commentText-${reviewId}` : `replyText-${parentCommentId}`
  );
  const button = input.nextElementSibling;
  button.disabled = true;

  try {
    const data = await callApi("/api/comment/create", "POST", {
      reviewId,
      commentText: input.value,
      parentCommentId,
    });
    if (data.success) {
      input.value = "";
      showCommentMessage(reviewId, parentCommentId === null ? "Comment added." : "Reply added.", "success");
      await loadComments(reviewId);
    } else {
      showCommentMessage(reviewId, data.message, "error");
    }
  } catch (err) {
    showCommentMessage(reviewId, "Could not reach the server. Please try again.", "error");
  } finally {
    button.disabled = false;
  }
}

// The Delete button is only drawn on the member's own comments (isOwn), but
// delete_comment also checks the owner itself.
async function deleteComment(reviewId, commentId) {
  try {
    const data = await callApi("/api/comment/delete", "DELETE", { commentId });
    if (data.success) {
      const kept = data.deleted.repliesKept ? " Its replies have been kept." : "";
      showCommentMessage(reviewId, `Comment deleted.${kept}`, "success");
      await loadComments(reviewId);
    } else {
      showCommentMessage(reviewId, data.message, "error");
    }
  } catch (err) {
    showCommentMessage(reviewId, "Could not reach the server. Please try again.", "error");
  }
}

// Sends a request with the login token and returns the JSON reply.
async function callApi(url, method = "GET", body) {
  const headers = { Authorization: `Bearer ${localStorage.getItem("token")}` };
  if (body) headers["Content-Type"] = "application/json";
  const res = await fetch(url, { method, headers, body: body && JSON.stringify(body) });
  if (res.status === 401) logout();
  return res.json();
}

function showCommentMessage(reviewId, msg, type) {
  const el = document.getElementById(`commentMessage-${reviewId}`);
  el.textContent = msg;
  el.className = `message ${type}`;
}

// Same format as the brief, e.g. 4/3/2026, 4:30:16 PM
function formatDate(value) {
  return new Date(value).toLocaleString("en-US");
}

// Reviews and comments are written by members, so they are escaped before display.
function escapeHtml(text) {
  const div = document.createElement("div");
  div.textContent = text ?? "";
  return div.innerHTML;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}

function showError(msg) {
  const el = document.getElementById("message");
  el.textContent = msg;
  el.className = "message error";
}