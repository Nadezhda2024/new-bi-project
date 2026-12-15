-- Очищенный справочник актуальных карточек товаров WB.
CREATE TABLE IF NOT EXISTS core.dim_content_cards (
    nm_id BIGINT PRIMARY KEY,
    imt_id BIGINT,
    vendor_code TEXT,
    subject_id INTEGER,
    subject_name TEXT,
    brand TEXT,
    title TEXT,
    description TEXT,
    length_cm NUMERIC(10,2),
    width_cm NUMERIC(10,2),
    height_cm NUMERIC(10,2),
    volume_liters NUMERIC(10,3),
    photos_count INTEGER,
    has_video BOOLEAN,
    characteristics JSONB,
    tags JSONB,
    updated_at_wb TIMESTAMPTZ
);

ALTER TABLE core.dim_content_cards
ADD COLUMN IF NOT EXISTS description TEXT;

ALTER TABLE core.dim_content_cards
ADD COLUMN IF NOT EXISTS characteristics JSONB;

TRUNCATE TABLE core.dim_content_cards;

WITH latest_cards AS (
    SELECT DISTINCT ON (cards.nm_id)
        cards.*
    FROM staging.raw_content_cards AS cards
    WHERE cards.nm_id IS NOT NULL
    ORDER BY cards.nm_id,
             cards.updated_at_wb DESC NULLS LAST,
             cards._loaded_at DESC NULLS LAST
)
INSERT INTO core.dim_content_cards (
    nm_id,
    imt_id,
    vendor_code,
    subject_id,
    subject_name,
    brand,
    title,
    description,
    length_cm,
    width_cm,
    height_cm,
    volume_liters,
    photos_count,
    has_video,
    characteristics,
    tags,
    updated_at_wb
)
SELECT
    cards.nm_id,
    cards.imt_id,
    NULLIF(TRIM(cards.vendor_code), ''),
    cards.subject_id,
    NULLIF(TRIM(cards.subject_name), ''),
    NULLIF(TRIM(cards.brand), ''),
    NULLIF(TRIM(cards.title), ''),
    NULLIF(TRIM(cards.description), ''),
    cards.length_cm,
    cards.width_cm,
    cards.height_cm,
    cards.volume_liters,
    cards.photos_count,
    cards.has_video,
    CASE
        WHEN jsonb_typeof(cards.characteristics) = 'object'
          OR jsonb_typeof(cards.characteristics) = 'array'
        THEN cards.characteristics
        ELSE '[]'::JSONB
    END,
    CASE
        WHEN jsonb_typeof(cards.tags) = 'array' THEN cards.tags
        ELSE '[]'::JSONB
    END,
    cards.updated_at_wb
FROM latest_cards AS cards;

ALTER TABLE core.dim_content_cards OWNER TO wb_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE core.dim_content_cards TO wb_user;
