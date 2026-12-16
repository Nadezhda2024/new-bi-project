DROP TABLE IF EXISTS core.dim_cards CASCADE;

CREATE TABLE core.dim_cards (
    nm_id BIGINT PRIMARY KEY,
    imt_id BIGINT,
    vendor_code TEXT,
    subject_id INTEGER,
    subject_name TEXT,
    brand TEXT,
    title TEXT,
    description TEXT,
    photos JSONB,
    video TEXT,
    dimensions JSONB,
    characteristics JSONB,
    tags JSONB,
    updated_at TIMESTAMPTZ
);

INSERT INTO core.dim_cards (
    nm_id, imt_id, vendor_code, subject_id, subject_name, brand, title,
    description, photos, video, dimensions, characteristics, tags, updated_at
)
SELECT
    cards.nm_id,
    COALESCE(cards.imt_id, products.imt_id),
    COALESCE(NULLIF(cards.vendor_code, ''), products.vendor_code),
    COALESCE(cards.subject_id, products.subject_id::INTEGER),
    COALESCE(NULLIF(cards.subject_name, ''), products.subject_name),
    COALESCE(NULLIF(cards.brand, ''), products.brand),
    COALESCE(NULLIF(cards.title, ''), products.title),
    COALESCE(NULLIF(cards.description, ''), products.description),
    COALESCE(cards.photos, products.photos),
    cards.video,
    COALESCE(cards.dimensions, products.dimensions),
    COALESCE(cards.characteristics, products.characteristics),
    COALESCE(cards.tags, products.tags),
    COALESCE(cards.updated_at, products.updated_at::TIMESTAMPTZ)
FROM staging.raw_content_cards AS cards
LEFT JOIN staging.products AS products USING (nm_id)
ON CONFLICT (nm_id) DO UPDATE SET
    imt_id = EXCLUDED.imt_id,
    vendor_code = EXCLUDED.vendor_code,
    subject_id = EXCLUDED.subject_id,
    subject_name = EXCLUDED.subject_name,
    brand = EXCLUDED.brand,
    title = EXCLUDED.title,
    description = EXCLUDED.description,
    photos = EXCLUDED.photos,
    video = EXCLUDED.video,
    dimensions = EXCLUDED.dimensions,
    characteristics = EXCLUDED.characteristics,
    tags = EXCLUDED.tags,
    updated_at = EXCLUDED.updated_at;
