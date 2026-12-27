CREATE TABLE IF NOT EXISTS mart.dim_items (
    item_key TEXT PRIMARY KEY,
    marketplace TEXT NOT NULL,
    offer_id TEXT,
    barcode TEXT,
    product_name TEXT,
    category_name TEXT,
    photo_url TEXT,
    current_cost_price NUMERIC,
    is_active BOOLEAN
);

ALTER TABLE mart.dim_items
    ADD COLUMN IF NOT EXISTS photo_url TEXT;

ALTER TABLE mart.dim_items
    ADD COLUMN IF NOT EXISTS category_name TEXT;

ALTER TABLE mart.dim_items
    ADD COLUMN IF NOT EXISTS content_rating NUMERIC(5, 2),
    ADD COLUMN IF NOT EXISTS media_rating INTEGER,
    ADD COLUMN IF NOT EXISTS text_rating INTEGER,
    ADD COLUMN IF NOT EXISTS attributes_rating INTEGER,
    ADD COLUMN IF NOT EXISTS photos_count INTEGER,
    ADD COLUMN IF NOT EXISTS has_video BOOLEAN,
    ADD COLUMN IF NOT EXISTS has_8_plus_images BOOLEAN,
    ADD COLUMN IF NOT EXISTS has_rich_content BOOLEAN,
    ADD COLUMN IF NOT EXISTS has_70_plus_attributes BOOLEAN,
    ADD COLUMN IF NOT EXISTS filled_attributes_count INTEGER,
    ADD COLUMN IF NOT EXISTS default_attributes_count INTEGER,
    ADD COLUMN IF NOT EXISTS title_length INTEGER,
    ADD COLUMN IF NOT EXISTS description_length INTEGER,
    ADD COLUMN IF NOT EXISTS improve_tips TEXT,
    ADD COLUMN IF NOT EXISTS is_content_ready BOOLEAN;

ALTER TABLE mart.dim_items
    ADD COLUMN IF NOT EXISTS is_active BOOLEAN;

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

    UNION ALL

    SELECT 'Ozon'::TEXT AS marketplace, sku::TEXT AS item_key
    FROM mart.ozon_dim_cards
    WHERE sku IS NOT NULL AND sku <> 0 AND COALESCE(is_archived, FALSE) = FALSE

    UNION ALL

    SELECT 'WB'::TEXT AS marketplace, nm_id::TEXT AS item_key
    FROM mart.dim_cards
    WHERE nm_id IS NOT NULL AND nm_id <> 0 AND is_active_card = TRUE
),
unique_keys AS (
    SELECT DISTINCT ON (item_key)
        item_key,
        marketplace
    FROM all_keys
    WHERE NOT (
        marketplace = 'WB'
        AND item_key ~ '^[0-9]{13}$'
        AND EXISTS (
            SELECT 1
            FROM mart.dim_sku AS s
            JOIN mart.dim_cards AS c
                ON c.nm_id = s.nm_id
            WHERE s.barcode = all_keys.item_key
              AND c.nm_id IS NOT NULL
        )
    )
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
        NULLIF(NULLIF(BTRIM(cards.subject_name), ''), 'UNKNOWN') AS category_name,
        NULLIF(BTRIM(cards.main_photo_url), 'UNKNOWN') AS photo_url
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
        NULLIF(NULLIF(BTRIM(cards.subject_name), ''), 'UNKNOWN') AS category_name,
        NULLIF(BTRIM(cards.main_photo_url), 'UNKNOWN') AS photo_url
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
        CASE
            WHEN cards.sku = 0
                THEN 'Реклама и служебные'
            ELSE NULL
        END AS category_name,
        COALESCE(
            NULLIF(BTRIM(products.raw_payload -> 'primary_image' ->> 0), ''),
            NULLIF(BTRIM(products.raw_payload -> 'images' ->> 0), ''),
            attrs.primary_image
        ) AS photo_url
    FROM mart.ozon_dim_cards AS cards
    LEFT JOIN staging.ozon_products AS products
        ON products.sku = cards.sku
    LEFT JOIN core.ozon_product_attributes AS attrs
        ON attrs.product_id = cards.product_id
),
fallback_attributes AS (
    SELECT * FROM wb_sku_attributes
    UNION ALL
    SELECT * FROM wb_card_attributes
    UNION ALL
    SELECT * FROM ozon_attributes
),
resolved_attribute_values AS (
    SELECT
        keys.item_key,
        keys.marketplace,
        COALESCE(
            NULLIF(NULLIF(BTRIM(sales.offer_id), ''), 'UNKNOWN'),
            NULLIF(NULLIF(BTRIM(fallback.offer_id), ''), 'UNKNOWN'),
            wb_hist.supplier_article,
            CASE
                WHEN keys.item_key = '0' AND keys.marketplace = 'Ozon' THEN 'Реклама без SKU'
                WHEN keys.item_key = 'UNKNOWN' THEN 'Архив WB'
                ELSE keys.item_key
            END
        ) AS offer_id,
        COALESCE(
            NULLIF(NULLIF(BTRIM(sales.barcode), ''), 'UNKNOWN'),
            NULLIF(NULLIF(BTRIM(fallback.barcode), ''), 'UNKNOWN')
        ) AS barcode,
        CASE
            WHEN keys.item_key = '0' AND keys.marketplace = 'Ozon'
                THEN 'Реклама Ozon (общий расход без SKU)'
            WHEN keys.item_key = 'UNKNOWN'
                THEN 'Архивные операции WB (без SKU)'
            ELSE COALESCE(
                NULLIF(NULLIF(BTRIM(sales.product_name), ''), 'UNKNOWN'),
                NULLIF(NULLIF(BTRIM(fallback.product_name), ''), 'UNKNOWN'),
                wb_hist.title,
                'Товар ' || keys.item_key
            )
        END AS product_name,
        COALESCE(fallback.category_name, wb_hist.subject_name) AS category_name,
        fallback.photo_url
    FROM unique_keys AS keys
    LEFT JOIN sales_attributes AS sales
        ON sales.item_key = keys.item_key
       AND sales.marketplace = keys.marketplace
    LEFT JOIN fallback_attributes AS fallback
        ON fallback.item_key = keys.item_key
       AND fallback.marketplace = keys.marketplace
    LEFT JOIN LATERAL (
        SELECT
            NULLIF(BTRIM(h.supplier_article), '') AS supplier_article,
            NULLIF(BTRIM(h.title), '') AS title,
            NULLIF(BTRIM(h.subject_name), '') AS subject_name
        FROM staging.raw_stock_history_metrics AS h
        WHERE keys.marketplace = 'WB'
          AND (
              h.nm_id::TEXT = keys.item_key
              OR h.nm_id IN (SELECT s.nm_id FROM core.dim_sku s WHERE s.barcode = keys.item_key)
          )
          AND NULLIF(BTRIM(h.subject_name), '') IS NOT NULL
        LIMIT 1
    ) AS wb_hist ON TRUE
),
resolved_attributes AS (
    SELECT
        item_key,
        marketplace,
        offer_id,
        barcode,
        product_name,
        category_name,
        photo_url
    FROM resolved_attribute_values AS values
)
INSERT INTO mart.dim_items (
    item_key,
    marketplace,
    offer_id,
    barcode,
    product_name,
    category_name,
    photo_url,
    current_cost_price,
    content_rating,
    media_rating,
    text_rating,
    attributes_rating,
    photos_count,
    has_video,
    has_8_plus_images,
    has_rich_content,
    has_70_plus_attributes,
    filled_attributes_count,
    default_attributes_count,
    title_length,
    description_length,
    improve_tips,
    is_content_ready,
    is_active
)
SELECT
    attributes.item_key,
    attributes.marketplace,
    attributes.offer_id,
    attributes.barcode,
    COALESCE(ozon_name.product_name, attributes.product_name) AS product_name,
    COALESCE(
        CASE
            WHEN attributes.item_key = '0' AND attributes.marketplace = 'Ozon'
                THEN 'Реклама Ozon (до подключения API)'
        END,
        attributes.category_name,
        sheet_cat.subject_name,
        wb_match.subject_name,
        CASE
            WHEN attributes.item_key = 'UNKNOWN' THEN 'Архивные операции WB'
            WHEN attributes.product_name ILIKE '%уменьшитель%кольц%' THEN 'Аксессуары для бижутерии'
            WHEN attributes.product_name ILIKE '%точилк%' THEN 'Точилки для ножей'
            WHEN attributes.product_name ILIKE '%саморез%' THEN 'Крепеж для авто'
            WHEN attributes.product_name ILIKE '%гайка%'
              OR attributes.product_name ILIKE '%болт%'
              OR attributes.product_name ILIKE '%шайба%' THEN 'Крепеж и метизы'
            WHEN attributes.product_name ILIKE '%держател%' THEN 'Держатели'
            WHEN attributes.product_name ILIKE '%крючок%'
              OR attributes.product_name ILIKE '%крючки%' THEN 'Крючки автомобильные'
            WHEN ozon_cards.is_archived = FALSE OR wb_cards.is_active_card = TRUE THEN 'Прочие активные товары'
            ELSE 'Архивные товары'
        END
    ) AS category_name,
    attributes.photo_url,
    costs.cost_price,
    ozon_cards.content_rating,
    ozon_cards.media_rating,
    ozon_cards.text_rating,
    ozon_cards.attributes_rating,
    CASE
        WHEN attributes.marketplace = 'WB' THEN wb_cards.photos_count
        ELSE ozon_cards.photos_count
    END AS photos_count,
    CASE
        WHEN attributes.marketplace = 'WB' THEN wb_cards.has_video
        ELSE ozon_cards.has_video
    END AS has_video,
    ozon_cards.has_8_plus_images,
    ozon_cards.has_rich_content,
    ozon_cards.has_70_plus_attributes,
    ozon_cards.filled_attributes_count,
    ozon_cards.default_attributes_count,
    ozon_cards.title_length,
    ozon_cards.description_length,
    ozon_cards.improve_tips,
    ozon_cards.is_content_ready,
    CASE
        WHEN attributes.item_key IN ('0', 'UNKNOWN') THEN FALSE
        WHEN attributes.marketplace = 'Ozon' THEN COALESCE(NOT COALESCE(ozon_cards.is_archived, FALSE), FALSE) AND (costs.cost_price IS NOT NULL OR EXISTS (SELECT 1 FROM mart.v_all_stocks_daily s WHERE s.item_key = attributes.item_key AND s.is_latest_snapshot = TRUE AND (s.available_stock + s.in_way_to_client) > 0) OR EXISTS (SELECT 1 FROM mart.v_all_orders_daily o WHERE o.item_key = attributes.item_key AND o.order_date >= CURRENT_DATE - INTERVAL '90 days' AND o.ordered_units > 0))
        WHEN attributes.marketplace = 'WB' THEN COALESCE(wb_cards.is_active_card, FALSE)
        ELSE FALSE
    END AS is_active
FROM resolved_attributes AS attributes
LEFT JOIN LATERAL (
    SELECT cards.name AS product_name
    FROM mart.ozon_dim_cards AS cards
    WHERE COALESCE(cards.is_archived, FALSE) = FALSE
      AND NULLIF(BTRIM(cards.name), '') IS NOT NULL
      AND (
          (
              attributes.offer_id IS NOT NULL
              AND LOWER(BTRIM(cards.offer_id)) = LOWER(BTRIM(attributes.offer_id))
          )
          OR (
              attributes.barcode IS NOT NULL
              AND BTRIM(cards.barcode) = BTRIM(attributes.barcode)
          )
      )
    ORDER BY
        CASE
            WHEN attributes.offer_id IS NOT NULL
             AND LOWER(BTRIM(cards.offer_id)) = LOWER(BTRIM(attributes.offer_id))
                THEN 0
            ELSE 1
        END,
        cards.sku
    LIMIT 1
) AS ozon_name ON TRUE
LEFT JOIN mart.ozon_dim_cards AS ozon_cards
    ON attributes.marketplace = 'Ozon'
   AND ozon_cards.sku::TEXT = attributes.item_key
LEFT JOIN LATERAL (
    SELECT
        cards.photos_count,
        cards.has_video,
        cards.is_active_card
    FROM mart.dim_cards AS cards
    LEFT JOIN mart.dim_sku AS sku
        ON sku.nm_id = cards.nm_id
    WHERE attributes.marketplace = 'WB'
      AND (
          cards.nm_id::TEXT = attributes.item_key
          OR sku.barcode = attributes.item_key
      )
    ORDER BY
        CASE
            WHEN cards.nm_id::TEXT = attributes.item_key THEN 0
            ELSE 1
        END
    LIMIT 1
) AS wb_cards ON TRUE
LEFT JOIN LATERAL (
    SELECT NULLIF(BTRIM(cp.subject_name), '') AS subject_name
    FROM staging.cost_prices AS cp
    WHERE NULLIF(BTRIM(cp.subject_name), '') IS NOT NULL
      AND (
          (attributes.barcode IS NOT NULL AND BTRIM(cp.barcode) = attributes.barcode)
          OR (attributes.offer_id IS NOT NULL AND LOWER(BTRIM(cp.supplier_article)) = LOWER(attributes.offer_id))
      )
    ORDER BY cp.valid_from DESC NULLS LAST
    LIMIT 1
) AS sheet_cat ON TRUE
LEFT JOIN LATERAL (
    SELECT NULLIF(NULLIF(BTRIM(c.subject_name), ''), 'UNKNOWN') AS subject_name
    FROM mart.dim_cards AS c
    LEFT JOIN mart.dim_sku AS s ON s.nm_id = c.nm_id
    WHERE NULLIF(NULLIF(BTRIM(c.subject_name), ''), 'UNKNOWN') IS NOT NULL
      AND (
          (attributes.barcode IS NOT NULL AND s.barcode = attributes.barcode)
          OR (attributes.offer_id IS NOT NULL AND LOWER(BTRIM(c.vendor_code)) = LOWER(attributes.offer_id))
      )
    LIMIT 1
) AS wb_match ON TRUE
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
