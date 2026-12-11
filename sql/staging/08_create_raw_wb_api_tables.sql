-- Raw WB API tables for content cards, feedbacks and questions
CREATE TABLE IF NOT EXISTS staging.raw_content_cards (
    nm_id BIGINT,
    imt_id BIGINT,
    vendor_code TEXT,
    subject_id INTEGER,
    subject_name TEXT,
    brand TEXT,
    title TEXT,
    description TEXT,
    length_cm NUMERIC(10,2),
    width_cm NUMERIC(10,2),
    height_cm NUMERIC(10,2),
    volume_liters NUMERIC(10,3),
    photos_count INTEGER,
    has_video BOOLEAN,
    characteristics JSONB,
    tags JSONB,
    sizes JSONB,
    created_at_wb TIMESTAMPTZ,
    updated_at_wb TIMESTAMPTZ,
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT,
    CONSTRAINT pk_staging_raw_content_cards PRIMARY KEY (nm_id)
);

CREATE TABLE IF NOT EXISTS staging.raw_feedbacks (
    feedback_id TEXT,
    nm_id BIGINT,
    imt_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    brand_name TEXT,
    product_name TEXT,
    user_name TEXT,
    product_valuation INTEGER,
    text TEXT,
    pros TEXT,
    cons TEXT,
    bables JSONB,
    was_viewed BOOLEAN,
    is_able_return_product_orders BOOLEAN,
    created_date TIMESTAMPTZ,
    answer_text TEXT,
    answer_state TEXT,
    state TEXT,
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT,
    CONSTRAINT pk_staging_raw_feedbacks PRIMARY KEY (feedback_id)
);

CREATE TABLE IF NOT EXISTS staging.raw_questions (
    question_id TEXT,
    nm_id BIGINT,
    imt_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    brand_name TEXT,
    product_name TEXT,
    text TEXT,
    created_date TIMESTAMPTZ,
    was_viewed BOOLEAN,
    answer_text TEXT,
    state TEXT,
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT,
    CONSTRAINT pk_staging_raw_questions PRIMARY KEY (question_id)
);

ALTER TABLE staging.raw_content_cards OWNER TO wb_user;
ALTER TABLE staging.raw_feedbacks OWNER TO wb_user;
ALTER TABLE staging.raw_questions OWNER TO wb_user;

CREATE INDEX IF NOT EXISTS idx_staging_raw_content_cards_imt_id
    ON staging.raw_content_cards (imt_id);
CREATE INDEX IF NOT EXISTS idx_staging_raw_content_cards_vendor_code
    ON staging.raw_content_cards (vendor_code);
CREATE INDEX IF NOT EXISTS idx_staging_raw_feedbacks_nm_id
    ON staging.raw_feedbacks (nm_id);
CREATE INDEX IF NOT EXISTS idx_staging_raw_feedbacks_created_date
    ON staging.raw_feedbacks (created_date);
CREATE INDEX IF NOT EXISTS idx_staging_raw_questions_nm_id
    ON staging.raw_questions (nm_id);
CREATE INDEX IF NOT EXISTS idx_staging_raw_questions_created_date
    ON staging.raw_questions (created_date);
