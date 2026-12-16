DROP TABLE IF EXISTS mart.dim_cards CASCADE;

CREATE TABLE mart.dim_cards (
    nm_id BIGINT PRIMARY KEY,
    is_active_card BOOLEAN NOT NULL,
    imt_id BIGINT NOT NULL,
    vendor_code TEXT NOT NULL,
    subject_id INTEGER NOT NULL,
    subject_name TEXT NOT NULL,
    brand TEXT NOT NULL,
    title TEXT NOT NULL,
    length_cm NUMERIC(12, 2),
    width_cm NUMERIC(12, 2),
    height_cm NUMERIC(12, 2),
    volume_liters NUMERIC(14, 4),
    photos_count INTEGER NOT NULL,
    has_video BOOLEAN NOT NULL,
    main_photo_url TEXT NOT NULL
);

TRUNCATE TABLE mart.dim_cards CASCADE;

WITH referenced_ids AS (
    SELECT nm_id FROM core.dim_sku WHERE nm_id IS NOT NULL AND nm_id <> 0
    UNION SELECT nm_id FROM core.fct_sales_funnel WHERE nm_id IS NOT NULL AND nm_id <> 0
    UNION SELECT nm_id FROM core.fct_advert_stats WHERE nm_id IS NOT NULL AND nm_id <> 0
    UNION SELECT nm_id FROM core.fct_advert_positions WHERE nm_id IS NOT NULL AND nm_id <> 0
    UNION SELECT nm_id FROM core.fct_feedbacks WHERE nm_id IS NOT NULL AND nm_id <> 0
    UNION SELECT nm_id FROM core.fct_questions WHERE nm_id IS NOT NULL AND nm_id <> 0
),
cards AS (
    SELECT
        nm_id, TRUE AS is_active_card, imt_id, vendor_code, subject_id, subject_name, brand, title,
        photos, video, dimensions
    FROM core.dim_cards
    WHERE nm_id <> 0
    UNION ALL
    SELECT
        referenced_ids.nm_id,
        FALSE,
        0::BIGINT,
        'UNKNOWN'::TEXT,
        0::INTEGER,
        'UNKNOWN'::TEXT,
        'UNKNOWN'::TEXT,
        'UNKNOWN'::TEXT,
        NULL::JSONB,
        NULL::TEXT,
        NULL::JSONB
    FROM referenced_ids
    LEFT JOIN core.dim_cards USING (nm_id)
    WHERE core.dim_cards.nm_id IS NULL
),
converted AS (
    SELECT
        nm_id,
        is_active_card,
        COALESCE(imt_id, 0) AS imt_id,
        COALESCE(NULLIF(BTRIM(vendor_code), ''), 'UNKNOWN') AS vendor_code,
        COALESCE(subject_id, 0) AS subject_id,
        COALESCE(NULLIF(BTRIM(subject_name), ''), 'UNKNOWN') AS subject_name,
        COALESCE(NULLIF(BTRIM(brand), ''), 'UNKNOWN') AS brand,
        COALESCE(NULLIF(BTRIM(title), ''), 'UNKNOWN') AS title,
        NULLIF(dimensions ->> 'length', '')::NUMERIC / 10.0 AS length_cm,
        NULLIF(dimensions ->> 'width', '')::NUMERIC / 10.0 AS width_cm,
        NULLIF(dimensions ->> 'height', '')::NUMERIC / 10.0 AS height_cm,
        CASE WHEN jsonb_typeof(photos) = 'array'
            THEN jsonb_array_length(photos) ELSE 0 END AS photos_count,
        (
            NULLIF(BTRIM(video), '') IS NOT NULL
            AND LOWER(BTRIM(video)) <> 'null'
        ) AS has_video,
        COALESCE(
            photos -> 0 ->> 'big',
            photos -> 0 ->> 'hq',
            photos -> 0 ->> 'c516x688',
            photos -> 0 ->> 'tm',
            'UNKNOWN'
        ) AS main_photo_url
    FROM cards
)
INSERT INTO mart.dim_cards (
    nm_id, is_active_card, imt_id, vendor_code, subject_id, subject_name, brand, title,
    length_cm, width_cm, height_cm, volume_liters, photos_count, has_video, main_photo_url
)
SELECT
    nm_id,
    is_active_card,
    imt_id,
    vendor_code,
    subject_id,
    subject_name,
    brand,
    title,
    length_cm,
    width_cm,
    height_cm,
    length_cm * width_cm * height_cm / 1000.0,
    photos_count,
    has_video,
    main_photo_url
FROM converted
UNION ALL
SELECT
    0, FALSE, 0, 'UNKNOWN', 0, 'UNKNOWN', 'UNKNOWN', 'UNKNOWN',
    0, 0, 0, 0, 0, FALSE, 'UNKNOWN';
