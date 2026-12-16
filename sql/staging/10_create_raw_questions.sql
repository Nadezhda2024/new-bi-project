DROP TABLE IF EXISTS staging.raw_questions CASCADE;

CREATE TABLE staging.raw_questions (
    id TEXT NOT NULL,
    text TEXT,
    created_date TIMESTAMPTZ,
    state TEXT,
    answer JSONB,
    product_details JSONB,
    was_viewed BOOLEAN,
    is_warned BOOLEAN,
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT NOT NULL,
    CONSTRAINT pk_staging_raw_questions PRIMARY KEY (id)
);

CREATE INDEX idx_staging_raw_questions_nm_id
    ON staging.raw_questions (((product_details->>'nmId')::BIGINT));
CREATE INDEX idx_staging_raw_questions_created_date
    ON staging.raw_questions (created_date);

ALTER TABLE staging.raw_questions OWNER TO wb_user;
