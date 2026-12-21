CREATE TABLE IF NOT EXISTS staging.raw_advert_v4_fullstats (
    advert_id BIGINT NOT NULL,
    nm_id BIGINT NOT NULL,
    date DATE NOT NULL,
    placement TEXT NOT NULL,
    conversion_type TEXT NOT NULL,
    currency TEXT,
    views INTEGER,
    clicks INTEGER,
    ctr NUMERIC(8, 2),
    cpc NUMERIC(12, 2),
    sum NUMERIC(14, 2),
    atbs INTEGER,
    orders INTEGER,
    cr NUMERIC(8, 2),
    shks INTEGER,
    sum_price NUMERIC(14, 2),
    canceled INTEGER,
    avg_pos NUMERIC(8, 2),
    raw_payload JSONB,
    _loaded_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    _row_hash TEXT NOT NULL,
    CONSTRAINT pk_staging_raw_advert_v4_fullstats
        PRIMARY KEY (advert_id, nm_id, date, placement, conversion_type)
);

CREATE INDEX IF NOT EXISTS idx_staging_raw_advert_v4_fullstats_date
    ON staging.raw_advert_v4_fullstats (date);
CREATE INDEX IF NOT EXISTS idx_staging_raw_advert_v4_fullstats_nm_id
    ON staging.raw_advert_v4_fullstats (nm_id);

ALTER TABLE staging.raw_advert_v4_fullstats OWNER TO wb_user;
