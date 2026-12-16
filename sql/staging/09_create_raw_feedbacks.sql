DROP TABLE IF EXISTS staging.raw_feedbacks CASCADE;

CREATE TABLE staging.raw_feedbacks (
    id TEXT NOT NULL,
    text TEXT,
    pros TEXT,
    cons TEXT,
    product_valuation INTEGER,
    created_date TIMESTAMPTZ,
    answer JSONB,
    state TEXT,
    product_details JSONB,
    photo_links JSONB,
    video JSONB,
    was_viewed BOOLEAN,
    user_name TEXT,
    matching_size TEXT,
    is_able_supplier_feedback_valuation BOOLEAN,
    supplier_feedback_valuation INTEGER,
    is_able_supplier_product_valuation BOOLEAN,
    supplier_product_valuation INTEGER,
    is_able_return_product_orders BOOLEAN,
    return_product_orders_date TIMESTAMPTZ,
    bables JSONB,
    last_order_shk_id BIGINT,
    last_order_created_at TIMESTAMPTZ,
    color TEXT,
    subject_id INTEGER,
    subject_name TEXT,
    parent_feedback_id TEXT,
    child_feedback_id TEXT,
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT NOT NULL,
    CONSTRAINT pk_staging_raw_feedbacks PRIMARY KEY (id)
);

CREATE INDEX idx_staging_raw_feedbacks_nm_id
    ON staging.raw_feedbacks (((product_details->>'nmId')::BIGINT));
CREATE INDEX idx_staging_raw_feedbacks_created_date
    ON staging.raw_feedbacks (created_date);

ALTER TABLE staging.raw_feedbacks OWNER TO wb_user;
