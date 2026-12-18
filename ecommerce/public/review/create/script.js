// Create Review page.
// The member comes from the login token on the server; validation and error
// messages come from the create_review database function.

document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;

  // Prefill from the product chosen with "Write a Review" on the product page.
  const productId = localStorage.getItem("selectedProductId");
  const productName = localStorage.getItem("selectedProductName");
  if (productId) {
    document.getElementById("productId").value = productId;
  }
  setTitle(productName);

  // The product name only applies to the chosen product id.
  document.getElementById("productId").addEventListener("input", (e) => {
    setTitle(e.target.value.trim() === productId ? productName : null);
  });

  document.getElementById("createReviewForm").addEventListener("submit", createReview);
});

function setTitle(productName) {
  const title = productName ? `Create Review for ${productName}` : "Create Review";
  document.getElementById("pageTitle").textContent = title;
  document.title = `${title} – HydroMax Shop`;
}

// Empty fields are sent as null so the database reports them as missing.
function valueOrNull(id) {
  const value = document.getElementById(id).value.trim();
  return value === "" ? null : value;
}

async function createReview(event) {
  event.preventDefault();
  const token = localStorage.getItem("token");
  const button = document.getElementById("createBtn");
  button.disabled = true;

  try {
    const res = await fetch("/api/review/create", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`,
      },
      body: JSON.stringify({
        productId: valueOrNull("productId"),
        rating: valueOrNull("rating"),
        reviewText: document.getElementById("reviewText").value,
      }),
    });
    const data = await res.json();

    if (res.status === 401) {
      return logout();
    }
    if (data.success) {
      showMessage(`Review ${data.review.id} created. View it under My Reviews.`, "success");
      document.getElementById("rating").value = "";
      document.getElementById("reviewText").value = "";
      localStorage.removeItem("selectedProductId");
      localStorage.removeItem("selectedProductName");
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
