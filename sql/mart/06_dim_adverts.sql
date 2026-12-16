DROP TABLE IF EXISTS mart.dim_adverts CASCADE;

CREATE TABLE mart.dim_adverts (
    advert_id BIGINT PRIMARY KEY,
    advert_name TEXT NOT NULL,
    advert_type INTEGER NOT NULL,
    status INTEGER NOT NULL,
    payment_type TEXT NOT NULL,
    bid_type TEXT NOT NULL
);

TRUNCATE TABLE mart.dim_adverts CASCADE;

INSERT INTO mart.dim_adverts (
    advert_id, advert_name, advert_type, status, payment_type, bid_type
)
SELECT
    advert_id,
    COALESCE(NULLIF(BTRIM(name), ''), 'UNKNOWN'),
    COALESCE(type, 0),
    COALESCE(status, 0),
    COALESCE(NULLIF(BTRIM(payment_type), ''), 'UNKNOWN'),
    COALESCE(NULLIF(BTRIM(bid_type), ''), 'UNKNOWN')
FROM core.dim_adverts
ON CONFLICT (advert_id) DO UPDATE SET
    advert_name = EXCLUDED.advert_name,
    advert_type = EXCLUDED.advert_type,
    status = EXCLUDED.status,
    payment_type = EXCLUDED.payment_type,
    bid_type = EXCLUDED.bid_type;

INSERT INTO mart.dim_adverts (
    advert_id, advert_name, advert_type, status, payment_type, bid_type
)
VALUES (0, 'UNKNOWN', 0, 0, 'UNKNOWN', 'UNKNOWN')
ON CONFLICT (advert_id) DO UPDATE SET
    advert_name = EXCLUDED.advert_name,
    advert_type = EXCLUDED.advert_type,
    status = EXCLUDED.status,
    payment_type = EXCLUDED.payment_type,
    bid_type = EXCLUDED.bid_type;
