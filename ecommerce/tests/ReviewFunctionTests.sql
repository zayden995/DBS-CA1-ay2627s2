-- Tests for ReviewFunctions.sql
-- Run in pgAdmin's Query Tool (or psql) AFTER ReviewFunctions.sql.
-- Everything runs inside a transaction that is rolled back at the end,
-- so no test data is left in the database. Results appear as NOTICEs
-- (pgAdmin: "Messages" tab).
--
-- Test data used (from the seeded database):
--   member 2 (johnsmith) has products 1, 3, 5, 11, 17 in COMPLETED orders
--   member 3 (janetaylor) has products 2, 5, 7, 8, 11 in COMPLETED orders
--   member 4 (mikewong) has product 4 only in a PACKING order
--   member 1 (admin) has no orders

BEGIN;

-- Helper (temporary, dropped with the session): runs a statement and checks
-- that it fails with the expected SQLSTATE and message text.
CREATE FUNCTION pg_temp.expect_error(p_label TEXT, p_sql TEXT, p_state TEXT, p_msg TEXT)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE v_state TEXT; v_msg TEXT;
BEGIN
    EXECUTE p_sql;
    RAISE NOTICE 'FAIL  %: no error was raised', p_label;
EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
    IF v_state = p_state AND v_msg LIKE '%' || p_msg || '%' THEN
        RAISE NOTICE 'PASS  %: [%] %', p_label, v_state, v_msg;
    ELSE
        RAISE NOTICE 'FAIL  %: got [%] %', p_label, v_state, v_msg;
    END IF;
END $$;

CREATE FUNCTION pg_temp.expect_true(p_label TEXT, p_ok BOOLEAN)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE '%  %', CASE WHEN p_ok THEN 'PASS' ELSE 'FAIL' END, p_label;
END $$;

-- ---------------- create_review ----------------
SELECT pg_temp.expect_true('C1 create valid review',
    (SELECT rating = 5 AND review_text = 'Keeps water cold all day.'
       FROM create_review(2, 1, 5, '  Keeps water cold all day.  ')));

SELECT pg_temp.expect_error('C2 duplicate review for same product',
    'SELECT * FROM create_review(2, 1, 4, ''Again'')', '23505', 'already reviewed');

SELECT pg_temp.expect_error('C3 product never ordered',
    'SELECT * FROM create_review(2, 2, 4, ''Nice'')', '42501', 'products you have ordered');

SELECT pg_temp.expect_error('C4 order not completed (PACKING)',
    'SELECT * FROM create_review(4, 4, 4, ''Nice'')', '42501', 'after your order is completed');

SELECT pg_temp.expect_error('C5 rating too high',
    'SELECT * FROM create_review(2, 3, 6, ''Nice'')', '23514', 'between 1 and 5');

SELECT pg_temp.expect_error('C6 rating too low',
    'SELECT * FROM create_review(2, 3, 0, ''Nice'')', '23514', 'between 1 and 5');

SELECT pg_temp.expect_error('C7 rating missing',
    'SELECT * FROM create_review(2, 3, NULL, ''Nice'')', '23514', 'Rating is required');

SELECT pg_temp.expect_error('C8 blank review text',
    'SELECT * FROM create_review(2, 3, 4, ''   '')', '23514', 'cannot be empty');

SELECT pg_temp.expect_error('C9 product does not exist',
    'SELECT * FROM create_review(2, 9999, 4, ''Nice'')', 'P0002', 'does not exist');

SELECT pg_temp.expect_error('C10 member does not exist',
    'SELECT * FROM create_review(9999, 1, 4, ''Nice'')', 'P0002', 'does not exist');

SELECT pg_temp.expect_error('C11 member with no orders (admin)',
    'SELECT * FROM create_review(1, 1, 4, ''Nice'')', '42501', 'products you have ordered');

-- A second member can review the same product.
SELECT pg_temp.expect_true('C12 another member reviews product 5',
    (SELECT COUNT(*) = 1 FROM create_review(3, 5, 3, 'Lid leaks a little.')));

-- ---------------- get_reviews ----------------
SELECT pg_temp.expect_true('G1 member 2 sees exactly their own review',
    (SELECT COUNT(*) = 1 AND bool_and(product_id = 1) FROM get_reviews(2)));

SELECT pg_temp.expect_true('G2 member with no reviews gets an empty list',
    (SELECT COUNT(*) = 0 FROM get_reviews(5)));

SELECT pg_temp.expect_error('G3 member does not exist',
    'SELECT * FROM get_reviews(9999)', 'P0002', 'does not exist');

-- ---------------- update_review ----------------
SELECT pg_temp.expect_true('U1 owner updates own review',
    (SELECT rating = 3 AND review_text = 'Dented after a drop.' AND updated_at >= created_at
       FROM update_review(2, (SELECT id FROM review WHERE member_id = 2 AND product_id = 1),
                          3, 'Dented after a drop.')));

SELECT pg_temp.expect_error('U2 another member updates it',
    format('SELECT * FROM update_review(3, %s, 1, ''Hacked'')',
           (SELECT id FROM review WHERE member_id = 2 AND product_id = 1)),
    '42501', 'only update your own');

SELECT pg_temp.expect_error('U3 review does not exist',
    'SELECT * FROM update_review(2, 999999, 4, ''Nice'')', 'P0002', 'does not exist');

SELECT pg_temp.expect_error('U4 invalid rating on update',
    format('SELECT * FROM update_review(2, %s, 9, ''Nice'')',
           (SELECT id FROM review WHERE member_id = 2 AND product_id = 1)),
    '23514', 'between 1 and 5');

SELECT pg_temp.expect_error('U5 blank text on update',
    format('SELECT * FROM update_review(2, %s, 4, '''')',
           (SELECT id FROM review WHERE member_id = 2 AND product_id = 1)),
    '23514', 'cannot be empty');

-- ---------------- delete_review ----------------
-- Add comments (direct inserts until the comment functions exist) to
-- prove that deleting a review also deletes its comments and replies.
INSERT INTO comment (review_id, member_id, comment_text)
SELECT id, 3, 'Mine dented too.' FROM review WHERE member_id = 2 AND product_id = 1;
INSERT INTO comment (review_id, member_id, parent_comment_id, comment_text)
SELECT c.review_id, 2, c.id, 'Sorry to hear that.'
FROM comment c JOIN review r ON r.id = c.review_id
WHERE r.member_id = 2 AND r.product_id = 1;

SELECT pg_temp.expect_error('D1 another member deletes it',
    format('SELECT * FROM delete_review(3, %s)',
           (SELECT id FROM review WHERE member_id = 2 AND product_id = 1)),
    '42501', 'only delete your own');

SELECT pg_temp.expect_true('D2 owner deletes review; 2 comments removed with it',
    (SELECT deleted_comment_count = 2
       FROM delete_review(2, (SELECT id FROM review WHERE member_id = 2 AND product_id = 1))));

SELECT pg_temp.expect_true('D3 no comments left for the deleted review',
    NOT EXISTS (SELECT 1 FROM comment c
                WHERE NOT EXISTS (SELECT 1 FROM review r WHERE r.id = c.review_id)));

SELECT pg_temp.expect_error('D4 delete a review that no longer exists',
    'SELECT * FROM delete_review(2, 999999)', 'P0002', 'does not exist');

ROLLBACK;
