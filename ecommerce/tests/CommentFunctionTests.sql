-- Tests for CommentFunctions.sql
-- Run in pgAdmin's Query Tool (or psql) AFTER ReviewFunctions.sql and
-- CommentFunctions.sql. Everything runs inside a transaction that is rolled
-- back at the end, so no test data is left in the database. Results appear
-- as NOTICEs (pgAdmin: "Messages" tab).
--
-- Test data used (from the seeded database):
--   member 2 (johnsmith) writes the main review, on product 1
--   member 3 (janetaylor) writes a second review, on product 2
--   members 3, 4 (mikewong) and 5 comment and reply

BEGIN;

-- Helpers (temporary, dropped with the session), as in ReviewFunctionTests.sql.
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

-- A NULL result (for example, no row found) counts as a failure.
CREATE FUNCTION pg_temp.expect_true(p_label TEXT, p_ok BOOLEAN)
RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    RAISE NOTICE '%  %', CASE WHEN p_ok THEN 'PASS' ELSE 'FAIL' END, p_label;
END $$;

-- Look up test rows by their text, because generated ids change every run.
CREATE FUNCTION pg_temp.rid(p_member_id INT)
RETURNS INT LANGUAGE sql AS $$
    SELECT id FROM review WHERE member_id = p_member_id AND product_id IN (1, 2);
$$;

CREATE FUNCTION pg_temp.cid(p_text TEXT)
RETURNS INT LANGUAGE sql AS $$
    SELECT id FROM comment WHERE comment_text = p_text;
$$;

SELECT pg_temp.expect_true('S1 set up two reviews',
    (SELECT COUNT(*) = 1 FROM create_review(2, 1, 5, 'Keeps water cold all day.'))
    AND (SELECT COUNT(*) = 1 FROM create_review(3, 2, 4, 'Good value.')));

-- ---------------- create_comment ----------------
SELECT pg_temp.expect_true('C1 another member comments on a review (text trimmed)',
    (SELECT parent_comment_id IS NULL AND comment_text = 'A' AND NOT is_deleted
       FROM create_comment(3, pg_temp.rid(2), '  A  ')));

SELECT pg_temp.expect_true('C2 review author replies on own review',
    (SELECT parent_comment_id = pg_temp.cid('A')
       FROM create_comment(2, pg_temp.rid(2), 'A1', pg_temp.cid('A'))));

SELECT pg_temp.expect_true('C3 reply to a reply',
    (SELECT parent_comment_id = pg_temp.cid('A1')
       FROM create_comment(4, pg_temp.rid(2), 'A1a', pg_temp.cid('A1'))));

SELECT pg_temp.expect_error('C4 review author starts a top-level comment',
    format('SELECT * FROM create_comment(2, %s, ''Mine'')', pg_temp.rid(2)),
    '42501', 'cannot comment on your own review');

SELECT pg_temp.expect_error('C5 blank comment text',
    format('SELECT * FROM create_comment(3, %s, ''   '')', pg_temp.rid(2)),
    '23514', 'cannot be empty');

SELECT pg_temp.expect_error('C6 comment text missing',
    format('SELECT * FROM create_comment(3, %s, NULL)', pg_temp.rid(2)),
    '23514', 'cannot be empty');

SELECT pg_temp.expect_error('C7 review ID missing',
    'SELECT * FROM create_comment(3, NULL, ''Hi'')', '23514', 'Review ID is required');

SELECT pg_temp.expect_error('C8 review does not exist',
    'SELECT * FROM create_comment(3, 999999, ''Hi'')', 'P0002', 'Review 999999 does not exist');

SELECT pg_temp.expect_error('C9 member does not exist',
    format('SELECT * FROM create_comment(9999, %s, ''Hi'')', pg_temp.rid(2)),
    'P0002', 'Member 9999 does not exist');

SELECT pg_temp.expect_error('C10 parent comment does not exist',
    format('SELECT * FROM create_comment(3, %s, ''Hi'', 999999)', pg_temp.rid(2)),
    'P0002', 'Comment 999999 does not exist');

SELECT pg_temp.expect_error('C11 parent comment is on another review',
    format('SELECT * FROM create_comment(4, %s, ''Hi'', %s)', pg_temp.rid(3), pg_temp.cid('A')),
    '23514', 'different review');

-- ---------------- get_comments ----------------
-- Add replies out of display order: B is created before A2, but A2 belongs
-- under A and must be listed first.
SELECT pg_temp.expect_true('G1 more comments added out of display order',
    (SELECT COUNT(*) = 1 FROM create_comment(4, pg_temp.rid(2), 'B'))
    AND (SELECT COUNT(*) = 1 FROM create_comment(5, pg_temp.rid(2), 'A2', pg_temp.cid('A')))
    AND (SELECT COUNT(*) = 1 FROM create_comment(3, pg_temp.rid(2), 'A1a1', pg_temp.cid('A1a'))));

SELECT pg_temp.expect_true('G2 replies listed under their parent with the right depth',
    (SELECT array_agg(g.comment_text || ':' || g.depth ORDER BY g.ord)
            = ARRAY['A:0', 'A1:1', 'A1a:2', 'A1a1:3', 'A2:1', 'B:0']
       FROM get_comments(3, pg_temp.rid(2)) WITH ORDINALITY AS g
            (comment_id, parent_comment_id, depth, username, comment_text,
             is_deleted, is_own, created_at, ord)));

SELECT pg_temp.expect_true('G3 username returned and own comments flagged',
    (SELECT bool_and(is_own = (username = 'janetaylor')) AND COUNT(*) FILTER (WHERE is_own) = 2
       FROM get_comments(3, pg_temp.rid(2))));

SELECT pg_temp.expect_true('G4 review with no comments returns an empty list',
    (SELECT COUNT(*) = 0 FROM get_comments(2, pg_temp.rid(3))));

SELECT pg_temp.expect_error('G5 review does not exist',
    'SELECT * FROM get_comments(2, 999999)', 'P0002', 'Review 999999 does not exist');

SELECT pg_temp.expect_error('G6 review ID missing',
    'SELECT * FROM get_comments(2, NULL)', '23514', 'Review ID is required');

SELECT pg_temp.expect_error('G7 member does not exist',
    format('SELECT * FROM get_comments(9999, %s)', pg_temp.rid(2)),
    'P0002', 'Member 9999 does not exist');

-- Build a chain of 50 replies to show that nesting depth is not limited.
DO $$
DECLARE v_parent INT; v_review INT := pg_temp.rid(3);
BEGIN
    FOR i IN 0..50 LOOP
        SELECT id INTO v_parent FROM create_comment(4, v_review, 'Level ' || i, v_parent);
    END LOOP;
END $$;

SELECT pg_temp.expect_true('G8 replies nested 50 levels deep are all returned',
    (SELECT COUNT(*) = 51 AND MAX(depth) = 50 AND bool_and(comment_text = 'Level ' || depth)
       FROM get_comments(2, pg_temp.rid(3))));

-- ---------------- delete_comment ----------------
SELECT pg_temp.expect_error('D1 another member deletes the comment',
    format('SELECT * FROM delete_comment(4, %s)', pg_temp.cid('A')),
    '42501', 'only delete your own comments');

SELECT pg_temp.expect_error('D2 review author deletes another member''s comment',
    format('SELECT * FROM delete_comment(2, %s)', pg_temp.cid('A')),
    '42501', 'only delete your own comments');

SELECT pg_temp.expect_error('D3 comment ID missing',
    'SELECT * FROM delete_comment(3, NULL)', '23514', 'Comment ID is required');

SELECT pg_temp.expect_error('D4 comment does not exist',
    'SELECT * FROM delete_comment(3, 999999)', 'P0002', 'Comment 999999 does not exist');

SELECT pg_temp.expect_error('D5 member does not exist',
    format('SELECT * FROM delete_comment(9999, %s)', pg_temp.cid('A')),
    'P0002', 'Member 9999 does not exist');

SELECT pg_temp.expect_true('D6 comment without replies is removed',
    (SELECT NOT replies_kept FROM delete_comment(4, pg_temp.cid('B'))));

SELECT pg_temp.expect_true('D7 removed comment no longer exists',
    pg_temp.cid('B') IS NULL);

SELECT pg_temp.expect_true('D8 comment with replies is only marked as deleted',
    (SELECT replies_kept FROM delete_comment(3, pg_temp.cid('A'))));

SELECT pg_temp.expect_true('D9 it shows as [comment deleted], without username',
    (SELECT COUNT(*) = 1 AND bool_and(is_deleted AND username IS NULL AND NOT is_own)
       FROM get_comments(3, pg_temp.rid(2)) WHERE comment_text = '[comment deleted]'));

SELECT pg_temp.expect_true('D10 its replies keep their text, order and depth',
    (SELECT array_agg(g.comment_text || ':' || g.depth ORDER BY g.ord)
            = ARRAY['[comment deleted]:0', 'A1:1', 'A1a:2', 'A1a1:3', 'A2:1']
       FROM get_comments(3, pg_temp.rid(2)) WITH ORDINALITY AS g
            (comment_id, parent_comment_id, depth, username, comment_text,
             is_deleted, is_own, created_at, ord)));

SELECT pg_temp.expect_error('D11 delete a comment that is already deleted',
    format('SELECT * FROM delete_comment(3, %s)', pg_temp.cid('A')),
    'P0002', 'already been deleted');

SELECT pg_temp.expect_error('D12 reply to a deleted comment',
    format('SELECT * FROM create_comment(4, %s, ''Hi'', %s)', pg_temp.rid(2), pg_temp.cid('A')),
    'P0002', 'has been deleted');

SELECT pg_temp.expect_true('D13 a reply under a deleted comment can still be replied to',
    (SELECT COUNT(*) = 1 FROM create_comment(3, pg_temp.rid(2), 'A2a', pg_temp.cid('A2'))));

SELECT pg_temp.expect_true('D14 get_reviews counts only comments that are not deleted',
    (SELECT comment_count = 5 FROM get_reviews(2) WHERE review_id = pg_temp.rid(2)));

ROLLBACK;
