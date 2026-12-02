-- CA1: Review and Comment tables
-- Run once against the ecommerce database, after the initial restore.
-- The 5 original tables are not modified.

BEGIN;

-- ------------------------------------------------------------------
-- review: a member's rating and text for a product.
-- One review per member per product (they update it to change it).
-- Rule enforced in create_review (not expressible as a constraint):
--   the member must have the product in one of their COMPLETED orders.
-- ------------------------------------------------------------------
CREATE TABLE review (
    id           SERIAL      PRIMARY KEY,
    member_id    INT         NOT NULL,
    product_id   INT         NOT NULL,
    rating       INT         NOT NULL,
    review_text  TEXT        NOT NULL,
    created_at   TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_review_member  FOREIGN KEY (member_id)  REFERENCES member(id),
    CONSTRAINT fk_review_product FOREIGN KEY (product_id) REFERENCES product(id),
    CONSTRAINT uq_review_member_product UNIQUE (member_id, product_id),
    CONSTRAINT chk_review_rating CHECK (rating BETWEEN 1 AND 5),
    CONSTRAINT chk_review_text_not_blank CHECK (btrim(review_text) <> '')
);

CREATE INDEX idx_review_product ON review(product_id);

-- ------------------------------------------------------------------
-- comment: a comment on a review, or a reply to another comment.
--   parent_comment_id IS NULL      -> top-level comment
--   parent_comment_id IS NOT NULL  -> reply (unlimited nesting)
-- Deleting a review deletes all its comments (ON DELETE CASCADE).
-- Deleting a comment that has replies soft-deletes it (is_deleted)
-- so other members' replies are kept; handled in delete_comment.
-- Rules enforced in create_comment / delete_comment:
--   the review author cannot create a top-level comment on their own
--   review (but may reply); members delete only their own comments.
-- ------------------------------------------------------------------
CREATE TABLE comment (
    id                 SERIAL     PRIMARY KEY,
    review_id          INT        NOT NULL,
    member_id          INT        NOT NULL,
    parent_comment_id  INT,
    comment_text       TEXT       NOT NULL,
    is_deleted         BOOLEAN    NOT NULL DEFAULT FALSE,
    created_at         TIMESTAMP  NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_comment_review FOREIGN KEY (review_id)
        REFERENCES review(id) ON DELETE CASCADE,
    CONSTRAINT fk_comment_member FOREIGN KEY (member_id)
        REFERENCES member(id),
    -- Target for the composite foreign key below.
    CONSTRAINT uq_comment_id_review UNIQUE (id, review_id),
    -- A reply must belong to the same review as the comment it replies to.
    CONSTRAINT fk_comment_parent_same_review FOREIGN KEY (parent_comment_id, review_id)
        REFERENCES comment(id, review_id) ON DELETE CASCADE,
    CONSTRAINT chk_comment_not_own_parent CHECK (parent_comment_id IS NULL OR parent_comment_id <> id),
    CONSTRAINT chk_comment_text_not_blank CHECK (btrim(comment_text) <> '')
);

CREATE INDEX idx_comment_review ON comment(review_id);
CREATE INDEX idx_comment_parent ON comment(parent_comment_id);

COMMIT;
