-- Создаём таблицу с аналитически значимыми данными о товарах и размерах.
CREATE TABLE IF NOT EXISTS core.dim_products (
    barcode TEXT PRIMARY KEY,
    chrt_id BIGINT,
    nm_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    brand TEXT,
    title TEXT,
    tech_size TEXT
);

-- Очищаем таблицу перед полной загрузкой.
TRUNCATE TABLE core.dim_products;

-- Распаковываем размеры и их штрихкоды, пропуская пустые значения.
WITH expanded AS (
    SELECT
        TRIM(sku.barcode) AS barcode,
        (size_item.value ->> 'chrtID')::BIGINT AS chrt_id,
        product.nm_id,
        TRIM(product.vendor_code) AS supplier_article,
        TRIM(product.subject_name) AS subject_name,
        TRIM(product.brand) AS brand,
        TRIM(product.title) AS title,
        TRIM(size_item.value ->> 'techSize') AS tech_size
    FROM staging.products AS product
    CROSS JOIN LATERAL jsonb_array_elements(
        CASE
            WHEN jsonb_typeof(product.sizes) = 'array' THEN product.sizes
            ELSE '[]'::JSONB
        END
    ) AS size_item(value)
    CROSS JOIN LATERAL jsonb_array_elements_text(
        CASE
            WHEN jsonb_typeof(size_item.value -> 'skus') = 'array'
                THEN size_item.value -> 'skus'
            ELSE '[]'::JSONB
        END
    ) AS sku(barcode)
)
INSERT INTO core.dim_products (
    barcode,
    chrt_id,
    nm_id,
    supplier_article,
    subject_name,
    brand,
    title,
    tech_size
)
SELECT
    barcode,
    chrt_id,
    nm_id,
    supplier_article,
    subject_name,
    brand,
    title,
    tech_size
FROM expanded
WHERE barcode IS NOT NULL
  AND barcode <> '';

-- Выдаём пользователю права на таблицу.
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE core.dim_products TO wb_user;
