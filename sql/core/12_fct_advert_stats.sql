DROP TABLE IF EXISTS core.fct_advert_stats CASCADE;

CREATE TABLE core.fct_advert_stats (
    advert_id BIGINT NOT NULL,
    nm_id BIGINT NOT NULL,
    date DATE NOT NULL,
    placement TEXT NOT NULL,
    conversion_type TEXT NOT NULL,
    views INTEGER,
    clicks INTEGER,
    ctr NUMERIC,
    cpc NUMERIC,
    sum NUMERIC,
    atbs INTEGER,
    orders INTEGER,
    cr NUMERIC,
    shks INTEGER,
    sum_price NUMERIC,
    canceled INTEGER,
    avg_pos NUMERIC,
    PRIMARY KEY (advert_id, nm_id, date, placement, conversion_type)
);

INSERT INTO core.fct_advert_stats (
    advert_id, nm_id, date, placement, conversion_type, views, clicks, ctr, cpc,
    sum, atbs, orders, cr, shks, sum_price, canceled, avg_pos
)
SELECT
    advert_id, nm_id, date, placement, conversion_type, views, clicks, ctr, cpc,
    sum, atbs, orders, cr, shks, sum_price, canceled, avg_pos
FROM staging.raw_advert_v4_fullstats
ON CONFLICT (advert_id, nm_id, date, placement, conversion_type) DO UPDATE SET
    views = EXCLUDED.views,
    clicks = EXCLUDED.clicks,
    ctr = EXCLUDED.ctr,
    cpc = EXCLUDED.cpc,
    sum = EXCLUDED.sum,
    atbs = EXCLUDED.atbs,
    orders = EXCLUDED.orders,
    cr = EXCLUDED.cr,
    shks = EXCLUDED.shks,
    sum_price = EXCLUDED.sum_price,
    canceled = EXCLUDED.canceled,
    avg_pos = EXCLUDED.avg_pos;
