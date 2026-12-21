CREATE TABLE IF NOT EXISTS staging.raw_advert_v0_positions (
    date DATE NOT NULL,
    advert_id BIGINT NOT NULL,
    nm_id BIGINT NOT NULL,
    pos_median NUMERIC(8, 2),
    pos_noboost_median NUMERIC(8, 2),
    pos_median_diff NUMERIC(8, 2),
    ranges JSONB,
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT NOT NULL,
    CONSTRAINT pk_staging_raw_advert_v0_positions
        PRIMARY KEY (date, advert_id, nm_id)
);

CREATE INDEX IF NOT EXISTS idx_staging_raw_advert_v0_positions_nm_id_date
    ON staging.raw_advert_v0_positions (nm_id, date);

ALTER TABLE staging.raw_advert_v0_positions OWNER TO wb_user;
