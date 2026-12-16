-- CA1: Review functions
-- create_review, update_review, delete_review, get_reviews
--
-- All validation and access control happen here, not in Node.js.
-- Each failed check raises an exception with a user-friendly message and
-- a standard SQLSTATE so the application can choose the HTTP status:
--   check_violation        (23514) -> 400 invalid input
--   no_data_found          (P0002) -> 404 member / product / review not found
--   insufficient_privilege (42501) -> 403 not allowed (not purchased / not owner)
--   unique_violation       (23505) -> 409 already reviewed
--
-- Usage in pgAdmin (member_id is the logged-in member):
--   SELECT * FROM create_review(2, 1, 5, 'Keeps water cold all day.');
--   SELECT * FROM get_reviews(2);
--   SELECT * FROM update_review(2, <review_id>, 4, 'Still good after a month.');
--   SELECT * FROM delete_review(2, <review_id>);

-- ------------------------------------------------------------------
-- Shared checks
-- ------------------------------------------------------------------
CREATE OR REPLACE FUNCTION check_member_exists(p_member_id INT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_member_id IS NULL THEN
        RAISE EXCEPTION 'Member ID is required.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member % does not exist.', p_member_id
            USING ERRCODE = 'no_data_found';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION check_review_input(p_rating INT, p_review_text TEXT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_rating IS NULL THEN
        RAISE EXCEPTION 'Rating is required.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'Rating must be between 1 and 5 (got %).', p_rating
            USING ERRCODE = 'check_violation';
    END IF;

    IF p_review_text IS NULL OR btrim(p_review_text) = '' THEN
        RAISE EXCEPTION 'Review text cannot be empty.'
            USING ERRCODE = 'check_violation';
    END IF;
END;
$$;

-- ------------------------------------------------------------------
-- get_reviews: all reviews written by a member, newest change first,
-- with the product name and how many comments each review has.
-- ------------------------------------------------------------------
DROP FUNCTION IF EXISTS get_reviews(INT);
CREATE FUNCTION get_reviews(p_member_id INT)
RETURNS TABLE (
    review_id      INT,
    product_id     INT,
    product_name   VARCHAR,
    rating         INT,
    review_text    TEXT,
    created_at     TIMESTAMP,
    updated_at     TIMESTAMP,
    comment_count  BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM check_member_exists(p_member_id);

    RETURN QUERY
    SELECT r.id,
           r.product_id,
           p.name,
           r.rating,
           r.review_text,
           r.created_at,
           r.updated_at,
           (SELECT COUNT(*) FROM comment c
             WHERE c.review_id = r.id AND NOT c.is_deleted)
    FROM review r
    JOIN product p ON p.id = r.product_id
    WHERE r.member_id = p_member_id
    ORDER BY r.updated_at DESC, r.id DESC;
END;
$$;

-- ------------------------------------------------------------------
-- create_review: a member reviews a product they received in a
-- COMPLETED order. One review per member per product.
-- ------------------------------------------------------------------
DROP FUNCTION IF EXISTS create_review(INT, INT, INT, TEXT);
CREATE FUNCTION create_review(
    p_member_id    INT,
    p_product_id   INT,
    p_rating       INT,
    p_review_text  TEXT
)
RETURNS SETOF review
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM check_member_exists(p_member_id);

    IF p_product_id IS NULL THEN
        RAISE EXCEPTION 'Product ID is required.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM product WHERE id = p_product_id) THEN
        RAISE EXCEPTION 'Product % does not exist.', p_product_id
            USING ERRCODE = 'no_data_found';
    END IF;

    PERFORM check_review_input(p_rating, p_review_text);

    -- Must have the product in at least one of their own COMPLETED orders.
    IF NOT EXISTS (
        SELECT 1
        FROM sale_order so
        JOIN sale_order_item soi ON soi.sale_order_id = so.id
        WHERE so.member_id = p_member_id
          AND soi.product_id = p_product_id
          AND so.status = 'COMPLETED'
    ) THEN
        IF EXISTS (
            SELECT 1
            FROM sale_order so
            JOIN sale_order_item soi ON soi.sale_order_id = so.id
            WHERE so.member_id = p_member_id
              AND soi.product_id = p_product_id
        ) THEN
            RAISE EXCEPTION 'You can only review this product after your order is completed.'
                USING ERRCODE = 'insufficient_privilege';
        ELSE
            RAISE EXCEPTION 'You can only review products you have ordered.'
                USING ERRCODE = 'insufficient_privilege';
        END IF;
    END IF;

    IF EXISTS (SELECT 1 FROM review
               WHERE member_id = p_member_id AND product_id = p_product_id) THEN
        RAISE EXCEPTION 'You have already reviewed this product. Update your existing review instead.'
            USING ERRCODE = 'unique_violation';
    END IF;

    RETURN QUERY
    INSERT INTO review (member_id, product_id, rating, review_text)
    VALUES (p_member_id, p_product_id, p_rating, btrim(p_review_text))
    RETURNING *;
END;
$$;

-- ------------------------------------------------------------------
-- update_review: a member changes the rating and text of their own review.
-- ------------------------------------------------------------------
DROP FUNCTION IF EXISTS update_review(INT, INT, INT, TEXT);
CREATE FUNCTION update_review(
    p_member_id    INT,
    p_review_id    INT,
    p_rating       INT,
    p_review_text  TEXT
)
RETURNS SETOF review
LANGUAGE plpgsql
AS $$
DECLARE
    v_owner_id INT;
BEGIN
    PERFORM check_member_exists(p_member_id);

    IF p_review_id IS NULL THEN
        RAISE EXCEPTION 'Review ID is required.'
            USING ERRCODE = 'check_violation';
    END IF;

    SELECT member_id INTO v_owner_id FROM review WHERE id = p_review_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % does not exist.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    IF v_owner_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only update your own reviews.'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    PERFORM check_review_input(p_rating, p_review_text);

    RETURN QUERY
    UPDATE review
       SET rating      = p_rating,
           review_text = btrim(p_review_text),
           updated_at  = CURRENT_TIMESTAMP
     WHERE id = p_review_id
    RETURNING *;
END;
$$;

-- ------------------------------------------------------------------
-- delete_review: a member deletes their own review. All comments on the
-- review are removed with it (comment.review_id ON DELETE CASCADE).
-- Returns the deleted review's id and how many comments were removed.
-- ------------------------------------------------------------------
DROP FUNCTION IF EXISTS delete_review(INT, INT);
CREATE FUNCTION delete_review(p_member_id INT, p_review_id INT)
RETURNS TABLE (deleted_review_id INT, deleted_comment_count BIGINT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_owner_id       INT;
    v_comment_count  BIGINT;
BEGIN
    PERFORM check_member_exists(p_member_id);

    IF p_review_id IS NULL THEN
        RAISE EXCEPTION 'Review ID is required.'
            USING ERRCODE = 'check_violation';
    END IF;

    SELECT member_id INTO v_owner_id FROM review WHERE id = p_review_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % does not exist.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    IF v_owner_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own reviews.'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    SELECT COUNT(*) INTO v_comment_count FROM comment WHERE review_id = p_review_id;

    DELETE FROM review WHERE id = p_review_id;

    RETURN QUERY SELECT p_review_id, v_comment_count;
END;
$$;
