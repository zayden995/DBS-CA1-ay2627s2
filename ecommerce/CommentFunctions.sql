-- CA1: Comment functions
-- create_comment, get_comments, delete_comment
--
-- Run AFTER ReviewFunctions.sql (check_member_exists is defined there).
--
-- All validation and access control happen here, not in Node.js.
-- Each failed check raises an exception with a user-friendly message and
-- a standard SQLSTATE so the application can choose the HTTP status:
--   check_violation        (23514) -> 400 invalid input
--   no_data_found          (P0002) -> 404 member / review / comment not found or deleted
--   insufficient_privilege (42501) -> 403 not allowed (own review / not owner)
--
-- Usage in pgAdmin (member_id is the logged-in member):
--   SELECT * FROM create_comment(3, <review_id>, 'How long does it stay cold?');
--   SELECT * FROM create_comment(2, <review_id>, 'About a day.', <comment_id>);
--   SELECT * FROM get_comments(2, <review_id>);
--   SELECT * FROM delete_comment(3, <comment_id>);

-- ------------------------------------------------------------------
-- create_comment: a member comments on a review (no parent given), or
-- replies to a comment on that review (p_parent_comment_id given).
-- The review's author cannot start a top-level comment, but may reply.
-- ------------------------------------------------------------------
DROP FUNCTION IF EXISTS create_comment(INT, INT, TEXT, INT);
CREATE FUNCTION create_comment(
    p_member_id          INT,
    p_review_id          INT,
    p_comment_text       TEXT,
    p_parent_comment_id  INT DEFAULT NULL
)
RETURNS SETOF comment
LANGUAGE plpgsql
AS $$
DECLARE
    v_review_author_id  INT;
    v_parent            comment%ROWTYPE;
BEGIN
    PERFORM check_member_exists(p_member_id);

    IF p_review_id IS NULL THEN
        RAISE EXCEPTION 'Review ID is required.'
            USING ERRCODE = 'check_violation';
    END IF;

    -- The row locks here and below stop the review or parent comment from
    -- being deleted between these checks and the INSERT.
    SELECT member_id INTO v_review_author_id
    FROM review WHERE id = p_review_id
    FOR KEY SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review % does not exist.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    IF p_parent_comment_id IS NULL THEN
        IF v_review_author_id = p_member_id THEN
            RAISE EXCEPTION 'You cannot comment on your own review, but you can reply to comments on it.'
                USING ERRCODE = 'insufficient_privilege';
        END IF;
    ELSE
        SELECT * INTO v_parent
        FROM comment WHERE id = p_parent_comment_id
        FOR SHARE;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'Comment % does not exist.', p_parent_comment_id
                USING ERRCODE = 'no_data_found';
        END IF;

        IF v_parent.review_id <> p_review_id THEN
            RAISE EXCEPTION 'Comment % belongs to a different review.', p_parent_comment_id
                USING ERRCODE = 'check_violation';
        END IF;

        IF v_parent.is_deleted THEN
            RAISE EXCEPTION 'You cannot reply to this comment because it has been deleted.'
                USING ERRCODE = 'no_data_found';
        END IF;
    END IF;

    IF p_comment_text IS NULL OR btrim(p_comment_text) = '' THEN
        RAISE EXCEPTION 'Comment text cannot be empty.'
            USING ERRCODE = 'check_violation';
    END IF;

    RETURN QUERY
    INSERT INTO comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (p_review_id, p_member_id, p_parent_comment_id, btrim(p_comment_text))
    RETURNING *;
END;
$$;

-- ------------------------------------------------------------------
-- get_comments: all comments and replies on a review, to any depth, in
-- display order: each reply directly under its parent, oldest first.
--   depth  : 0 for a top-level comment, 1 for a reply to it, and so on
--   is_own : TRUE if the member can delete this comment
-- A deleted comment is still listed, to keep its replies in place, but its
-- text is replaced and its author is hidden.
-- ------------------------------------------------------------------
DROP FUNCTION IF EXISTS get_comments(INT, INT);
CREATE FUNCTION get_comments(p_member_id INT, p_review_id INT)
RETURNS TABLE (
    comment_id         INT,
    parent_comment_id  INT,
    depth              INT,
    username           VARCHAR,
    comment_text       TEXT,
    is_deleted         BOOLEAN,
    is_own             BOOLEAN,
    created_at         TIMESTAMP
)
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM check_member_exists(p_member_id);

    IF p_review_id IS NULL THEN
        RAISE EXCEPTION 'Review ID is required.'
            USING ERRCODE = 'check_violation';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM review WHERE id = p_review_id) THEN
        RAISE EXCEPTION 'Review % does not exist.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    RETURN QUERY
    WITH RECURSIVE thread AS (
        -- Start with the review's top-level comments.
        SELECT c.id, 0 AS level, ARRAY[c.id] AS path
        FROM comment c
        WHERE c.review_id = p_review_id
          AND c.parent_comment_id IS NULL

        UNION ALL

        -- Then repeatedly add the replies to the comments found so far.
        SELECT c.id, t.level + 1, t.path || c.id
        FROM comment c
        JOIN thread t ON c.parent_comment_id = t.id
    )
    SELECT c.id,
           c.parent_comment_id,
           t.level,
           CASE WHEN c.is_deleted THEN NULL ELSE m.username END,
           CASE WHEN c.is_deleted THEN '[comment deleted]' ELSE c.comment_text END,
           c.is_deleted,
           c.member_id = p_member_id AND NOT c.is_deleted,
           c.created_at
    FROM thread t
    JOIN comment c ON c.id = t.id
    JOIN member m ON m.id = c.member_id
    -- path lists the ids from the top-level comment down to this one, so
    -- sorting by it puts every reply directly under its parent.
    ORDER BY t.path;
END;
$$;

-- ------------------------------------------------------------------
-- delete_comment: a member deletes their own comment.
--   With replies    -> only marked as deleted, so the replies are kept
--   Without replies -> the row is removed
-- Returns the comment's id and whether it was kept for its replies.
-- ------------------------------------------------------------------
DROP FUNCTION IF EXISTS delete_comment(INT, INT);
CREATE FUNCTION delete_comment(p_member_id INT, p_comment_id INT)
RETURNS TABLE (deleted_comment_id INT, replies_kept BOOLEAN)
LANGUAGE plpgsql
AS $$
DECLARE
    v_comment      comment%ROWTYPE;
    v_has_replies  BOOLEAN;
BEGIN
    PERFORM check_member_exists(p_member_id);

    IF p_comment_id IS NULL THEN
        RAISE EXCEPTION 'Comment ID is required.'
            USING ERRCODE = 'check_violation';
    END IF;

    -- Lock the comment so that no reply can be added between the check for
    -- replies and the DELETE, which would remove that reply as well.
    SELECT * INTO v_comment
    FROM comment WHERE id = p_comment_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Comment % does not exist.', p_comment_id
            USING ERRCODE = 'no_data_found';
    END IF;

    IF v_comment.member_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own comments.'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    IF v_comment.is_deleted THEN
        RAISE EXCEPTION 'Comment % has already been deleted.', p_comment_id
            USING ERRCODE = 'no_data_found';
    END IF;

    v_has_replies := EXISTS (SELECT 1 FROM comment
                             WHERE parent_comment_id = p_comment_id);

    IF v_has_replies THEN
        UPDATE comment SET is_deleted = TRUE WHERE id = p_comment_id;
    ELSE
        DELETE FROM comment WHERE id = p_comment_id;
    END IF;

    RETURN QUERY SELECT p_comment_id, v_has_replies;
END;
$$;
