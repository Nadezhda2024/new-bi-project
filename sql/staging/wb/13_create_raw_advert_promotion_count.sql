CREATE TABLE IF NOT EXISTS staging.raw_advert_promotion_count (
    advert_id BIGINT NOT NULL,
    type INTEGER,
    status INTEGER,
    change_time TIMESTAMPTZ,
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT NOT NULL,
    CONSTRAINT pk_staging_raw_advert_promotion_count PRIMARY KEY (advert_id)
);

CREATE INDEX IF NOT EXISTS idx_staging_raw_advert_promotion_count_status
    ON staging.raw_advert_promotion_count (status);

ALTER TABLE staging.raw_advert_promotion_count OWNER TO wb_user;
