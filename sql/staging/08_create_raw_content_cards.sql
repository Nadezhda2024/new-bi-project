DROP TABLE IF EXISTS staging.raw_content_cards CASCADE;

CREATE TABLE staging.raw_content_cards (
    nm_id BIGINT NOT NULL,
    imt_id BIGINT,
    nm_uuid TEXT,
    subject_id INTEGER,
    subject_name TEXT,
    vendor_code TEXT,
    brand TEXT,
    title TEXT,
    description TEXT,
    need_kiz BOOLEAN,
    photos JSONB,
    video TEXT,
    dimensions JSONB,
    characteristics JSONB,
    sizes JSONB,
    tags JSONB,
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ,
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT NOT NULL,
    CONSTRAINT pk_staging_raw_content_cards PRIMARY KEY (nm_id)
);

CREATE INDEX idx_staging_raw_content_cards_imt_id
    ON staging.raw_content_cards (imt_id);
CREATE INDEX idx_staging_raw_content_cards_vendor_code
    ON staging.raw_content_cards (vendor_code);

ALTER TABLE staging.raw_content_cards OWNER TO wb_user;
