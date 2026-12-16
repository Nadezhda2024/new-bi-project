DROP TABLE IF EXISTS core.fct_advert_positions CASCADE;

CREATE TABLE core.fct_advert_positions (
    date DATE NOT NULL,
    advert_id BIGINT NOT NULL,
    nm_id BIGINT NOT NULL,
    pos_median NUMERIC,
    pos_noboost_median NUMERIC,
    pos_median_diff NUMERIC,
    PRIMARY KEY (date, advert_id, nm_id)
);

INSERT INTO core.fct_advert_positions (
    date, advert_id, nm_id, pos_median, pos_noboost_median, pos_median_diff
)
SELECT date, advert_id, nm_id, pos_median, pos_noboost_median, pos_median_diff
FROM staging.raw_advert_v0_positions
ON CONFLICT (date, advert_id, nm_id) DO UPDATE SET
    pos_median = EXCLUDED.pos_median,
    pos_noboost_median = EXCLUDED.pos_noboost_median,
    pos_median_diff = EXCLUDED.pos_median_diff;
