DROP TABLE IF EXISTS core.ozon_dim_cards CASCADE;

CREATE TABLE core.ozon_dim_cards (
    sku BIGINT PRIMARY KEY,
    product_id BIGINT NOT NULL,
    offer_id TEXT,
    name TEXT,
    description_category_id BIGINT,
    type_id BIGINT,
    barcode TEXT,
    barcodes TEXT[],
    price NUMERIC(16, 2),
    old_price NUMERIC(16, 2),
    min_price NUMERIC(16, 2),
    vat TEXT,
    is_archived BOOLEAN
);

WITH ranked_cards AS (
    SELECT
        products.*,
        ROW_NUMBER() OVER (
            PARTITION BY products.sku
            ORDER BY products.is_archived ASC, products.product_id DESC
        ) AS row_num
    FROM staging.ozon_products AS products
    WHERE products.sku IS NOT NULL
      AND products.product_id IS NOT NULL
)
INSERT INTO core.ozon_dim_cards (
    sku, product_id, offer_id, name, description_category_id, type_id,
    barcode, barcodes, price, old_price, min_price, vat, is_archived
)
SELECT
    sku,
    product_id,
    offer_id,
    name,
    description_category_id,
    type_id,
    NULLIF(BTRIM(barcodes[1]), ''),
    barcodes,
    price,
    old_price,
    min_price,
    vat,
    is_archived
FROM ranked_cards
WHERE row_num = 1;
