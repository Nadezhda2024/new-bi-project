CREATE TABLE IF NOT EXISTS mart.dim_items (
    item_key TEXT PRIMARY KEY,
    marketplace TEXT NOT NULL,
    offer_id TEXT,
    barcode TEXT,
    product_name TEXT,
    photo_url TEXT,
    current_cost_price NUMERIC
);

ALTER TABLE mart.dim_items
    ADD COLUMN IF NOT EXISTS photo_url TEXT;

TRUNCATE TABLE mart.dim_items;

WITH all_keys AS (
    SELECT marketplace, item_key
    FROM mart.v_all_sales_pnl_daily
    WHERE item_key IS NOT NULL

    UNION ALL

    SELECT marketplace, item_key
    FROM mart.v_all_orders_daily
    WHERE item_key IS NOT NULL

    UNION ALL

    SELECT marketplace, item_key
    FROM mart.v_all_stocks_daily
    WHERE item_key IS NOT NULL

    UNION ALL

    SELECT marketplace, item_key
    FROM mart.v_all_advert_daily
    WHERE item_key IS NOT NULL

    UNION ALL

    SELECT marketplace, item_key
    FROM mart.v_all_funnel_daily
    WHERE item_key IS NOT NULL
),
unique_keys AS (
    SELECT DISTINCT ON (item_key)
        item_key,
        marketplace
    FROM all_keys
    ORDER BY
        item_key,
        CASE marketplace WHEN 'WB' THEN 1 ELSE 2 END
),
sales_attributes AS (
    SELECT DISTINCT ON (item_key)
        item_key,
        marketplace,
        offer_id,
        barcode,
        product_name
    FROM mart.v_all_sales_pnl_daily
    WHERE item_key IS NOT NULL
    ORDER BY
        item_key,
        CASE marketplace WHEN 'WB' THEN 1 ELSE 2 END,
        sale_date DESC
),
wb_sku_attributes AS (
    SELECT
        'WB'::TEXT AS marketplace,
        sku.barcode AS item_key,
        cards.vendor_code AS offer_id,
        sku.barcode AS barcode,
        cards.title AS product_name,
        NULLIF(
            BTRIM(cards.main_photo_url),
            'UNKNOWN'
        ) AS photo_url
    FROM mart.dim_sku AS sku
    JOIN mart.dim_cards AS cards
        ON cards.nm_id = sku.nm_id
),
wb_card_attributes AS (
    SELECT
        'WB'::TEXT AS marketplace,
        cards.nm_id::TEXT AS item_key,
        cards.vendor_code AS offer_id,
        (
            SELECT MIN(sku.barcode)
            FROM mart.dim_sku AS sku
            WHERE sku.nm_id = cards.nm_id
        ) AS barcode,
        cards.title AS product_name,
        NULLIF(
            BTRIM(cards.main_photo_url),
            'UNKNOWN'
        ) AS photo_url
    FROM mart.dim_cards AS cards
),
ozon_attributes AS (
    SELECT
        'Ozon'::TEXT AS marketplace,
        cards.sku::TEXT AS item_key,
        cards.offer_id,
        cards.barcode,
        CASE
            WHEN cards.sku = 0
                THEN 'Реклама Ozon (общий расход без SKU)'
            ELSE cards.name
        END AS product_name,
        COALESCE(
            NULLIF(
                BTRIM(products.raw_payload -> 'primary_image' ->> 0),
                ''
            ),
            NULLIF(
                BTRIM(products.raw_payload -> 'images' ->> 0),
                ''
            )
        ) AS photo_url
    FROM mart.ozon_dim_cards AS cards
    LEFT JOIN staging.ozon_products AS products
        ON products.sku = cards.sku
),
fallback_attributes AS (
    SELECT * FROM wb_sku_attributes
    UNION ALL
    SELECT * FROM wb_card_attributes
    UNION ALL
    SELECT * FROM ozon_attributes
),
resolved_attributes AS (
    SELECT
        keys.item_key,
        keys.marketplace,
        COALESCE(sales.offer_id, fallback.offer_id) AS offer_id,
        COALESCE(sales.barcode, fallback.barcode) AS barcode,
        CASE
            WHEN keys.item_key = '0' AND keys.marketplace = 'Ozon'
                THEN 'Реклама Ozon (общий расход без SKU)'
            ELSE COALESCE(sales.product_name, fallback.product_name)
        END AS product_name,
        fallback.photo_url
    FROM unique_keys AS keys
    LEFT JOIN sales_attributes AS sales
        ON sales.item_key = keys.item_key
       AND sales.marketplace = keys.marketplace
    LEFT JOIN fallback_attributes AS fallback
        ON fallback.item_key = keys.item_key
       AND fallback.marketplace = keys.marketplace
)
INSERT INTO mart.dim_items (
    item_key,
    marketplace,
    offer_id,
    barcode,
    product_name,
    photo_url,
    current_cost_price
)
SELECT
    attributes.item_key,
    attributes.marketplace,
    attributes.offer_id,
    attributes.barcode,
    attributes.product_name,
    attributes.photo_url,
    costs.cost_price
FROM resolved_attributes AS attributes
LEFT JOIN LATERAL (
    SELECT prices.cost_price
    FROM core.dim_cost_prices AS prices
    WHERE prices.barcode = attributes.barcode
      AND (
          prices.valid_to = DATE '9999-12-31'
          OR prices.valid_from = (
              SELECT MAX(latest.valid_from)
              FROM core.dim_cost_prices AS latest
              WHERE latest.barcode = attributes.barcode
          )
      )
    ORDER BY prices.valid_from DESC
    LIMIT 1
) AS costs ON TRUE;
