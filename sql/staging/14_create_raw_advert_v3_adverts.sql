CREATE TABLE IF NOT EXISTS staging.raw_advert_v3_adverts (
    advert_id BIGINT NOT NULL,
    status INTEGER,
    payment_type TEXT,
    bid_type TEXT,
    settings JSONB,
    nms JSONB,
    timestamps JSONB,
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT NOT NULL,
    CONSTRAINT pk_staging_raw_advert_v3_adverts PRIMARY KEY (advert_id)
);

CREATE INDEX IF NOT EXISTS idx_staging_raw_advert_v3_adverts_status
    ON staging.raw_advert_v3_adverts (status);

ALTER TABLE staging.raw_advert_v3_adverts OWNER TO wb_user;
