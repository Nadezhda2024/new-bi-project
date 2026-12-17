DROP TABLE IF EXISTS core.dim_adverts CASCADE;

CREATE TABLE core.dim_adverts (
    advert_id BIGINT PRIMARY KEY,
    type INTEGER,
    status INTEGER,
    payment_type TEXT,
    bid_type TEXT,
    name TEXT,
    nms BIGINT[],
    create_time TIMESTAMPTZ,
    change_time TIMESTAMPTZ
);

INSERT INTO core.dim_adverts (
    advert_id, type, status, payment_type, bid_type, name, nms, create_time, change_time
)
SELECT
    adverts.advert_id,
    promotions.type,
    COALESCE(adverts.status, promotions.status),
    NULLIF(BTRIM(adverts.payment_type), ''),
    NULLIF(BTRIM(adverts.bid_type), ''),
    adverts.settings ->> 'name',
    ARRAY(
        SELECT value::BIGINT
        FROM jsonb_array_elements_text(
            CASE
                WHEN jsonb_typeof(adverts.nms) = 'array' THEN adverts.nms
                ELSE '[]'::JSONB
            END
        ) AS items(value)
        WHERE value ~ '^[0-9]+$'
    ),
    NULLIF(adverts.timestamps ->> 'createTime', '')::TIMESTAMPTZ,
    promotions.change_time
FROM staging.raw_advert_v3_adverts AS adverts
LEFT JOIN staging.raw_advert_promotion_count AS promotions USING (advert_id)
ON CONFLICT (advert_id) DO UPDATE SET
    type = EXCLUDED.type,
    status = EXCLUDED.status,
    payment_type = EXCLUDED.payment_type,
    bid_type = EXCLUDED.bid_type,
    name = EXCLUDED.name,
    nms = EXCLUDED.nms,
    create_time = EXCLUDED.create_time,
    change_time = EXCLUDED.change_time;
