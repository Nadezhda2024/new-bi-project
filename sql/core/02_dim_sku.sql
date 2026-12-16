DROP TABLE IF EXISTS core.dim_sku CASCADE;

CREATE TABLE core.dim_sku (
    barcode TEXT PRIMARY KEY,
    chrt_id BIGINT,
    nm_id BIGINT,
    tech_size TEXT
);

WITH expanded AS (
    SELECT
        NULLIF(BTRIM(sku.value), '') AS barcode,
        NULLIF(size.value ->> 'chrtID', '')::BIGINT AS chrt_id,
        product.nm_id,
        size.value ->> 'techSize' AS tech_size
    FROM staging.products AS product
    CROSS JOIN LATERAL jsonb_array_elements(
        CASE
            WHEN jsonb_typeof(product.sizes) = 'array' THEN product.sizes
            ELSE '[]'::JSONB
        END
    ) AS size(value)
    CROSS JOIN LATERAL jsonb_array_elements_text(
        CASE
            WHEN jsonb_typeof(size.value -> 'skus') = 'array'
                THEN size.value -> 'skus'
            ELSE '[]'::JSONB
        END
    ) AS sku(value)
),
unique_barcodes AS (
    SELECT DISTINCT ON (barcode)
        barcode, chrt_id, nm_id, tech_size
    FROM expanded
    WHERE barcode IS NOT NULL
    ORDER BY barcode, nm_id, chrt_id NULLS LAST
)
INSERT INTO core.dim_sku (barcode, chrt_id, nm_id, tech_size)
SELECT barcode, chrt_id, nm_id, tech_size
FROM unique_barcodes
ON CONFLICT (barcode) DO UPDATE SET
    chrt_id = EXCLUDED.chrt_id,
    nm_id = EXCLUDED.nm_id,
    tech_size = EXCLUDED.tech_size;
