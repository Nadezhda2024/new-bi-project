CREATE TABLE IF NOT EXISTS mart.dim_sku (
    barcode TEXT PRIMARY KEY,
    supplier_article TEXT,
    subject_name TEXT,
    brand TEXT,
    title TEXT,
    abc_group CHAR(1),
    available_quantity BIGINT,
    recommended_supply_30d BIGINT,
    avg_rating NUMERIC(4, 2),
    photos_count INTEGER,
    has_video BOOLEAN,
    orders_count BIGINT NOT NULL DEFAULT 0,
    feedbacks_count BIGINT NOT NULL DEFAULT 0,
    negative_feedbacks_count BIGINT NOT NULL DEFAULT 0,
    negative_share_pct NUMERIC(8, 2)
);

TRUNCATE TABLE mart.dim_sku;

WITH sku_list AS (
    SELECT DISTINCT TRIM(barcode) AS barcode
    FROM mart.fct_sales_pnl_daily_sku
    WHERE barcode IS NOT NULL
      AND TRIM(barcode) <> ''
),
profit_rollup AS (
    SELECT
        barcode,
        SUM(COALESCE(marginal_profit, 0)) AS marginal_profit
    FROM mart.fct_sales_pnl_daily_sku
    GROUP BY barcode
),
positive_profit AS (
    SELECT
        barcode,
        GREATEST(marginal_profit, 0) AS positive_marginal_profit
    FROM profit_rollup
),
ranked_profit AS (
    SELECT
        barcode,
        positive_marginal_profit,
        SUM(positive_marginal_profit) OVER (
            ORDER BY positive_marginal_profit DESC, barcode
            ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
        ) AS cumulative_positive_profit,
        SUM(positive_marginal_profit) OVER () AS total_positive_profit
    FROM positive_profit
),
abc_metrics AS (
    SELECT
        barcode,
        CASE
            WHEN barcode = 'NO_SKU' THEN 'C'
            WHEN positive_marginal_profit <= 0 THEN 'C'
            WHEN cumulative_positive_profit / NULLIF(total_positive_profit, 0) <= 0.80 THEN 'A'
            WHEN cumulative_positive_profit / NULLIF(total_positive_profit, 0) <= 0.95 THEN 'B'
            ELSE 'C'
        END AS abc_group
    FROM ranked_profit
),
product_metrics AS (
    SELECT DISTINCT ON (barcode)
        TRIM(barcode) AS barcode,
        supplier_article,
        subject_name,
        brand,
        title,
        nm_id
    FROM core.dim_products
    WHERE barcode IS NOT NULL
      AND TRIM(barcode) <> ''
    ORDER BY TRIM(barcode), nm_id NULLS LAST
),
content_metrics AS (
    SELECT DISTINCT ON (product.barcode)
        product.barcode,
        cards.photos_count,
        cards.has_video
    FROM core.dim_products AS product
    LEFT JOIN core.dim_content_cards AS cards
        ON cards.nm_id = product.nm_id
    WHERE product.barcode IS NOT NULL
      AND TRIM(product.barcode) <> ''
    ORDER BY product.barcode,
             cards.updated_at_wb DESC NULLS LAST
),
feedback_metrics AS (
    SELECT
        product.barcode,
        COUNT(feedback.feedback_id) AS feedbacks_count,
        COUNT(feedback.feedback_id) FILTER (
            WHERE feedback.product_valuation BETWEEN 1 AND 3
        ) AS negative_feedbacks_count,
        ROUND(
            100.0 * COUNT(feedback.feedback_id) FILTER (
                WHERE feedback.product_valuation BETWEEN 1 AND 3
            ) / NULLIF(COUNT(feedback.feedback_id), 0),
            2
        ) AS negative_share_pct,
        ROUND(AVG(feedback.product_valuation), 2) AS avg_rating
    FROM core.dim_products AS product
    LEFT JOIN core.fct_feedbacks AS feedback
        ON feedback.nm_id = product.nm_id
    WHERE product.barcode IS NOT NULL
      AND TRIM(product.barcode) <> ''
    GROUP BY product.barcode
),
order_metrics AS (
    SELECT
        TRIM(barcode) AS barcode,
        COUNT(*) AS orders_count
    FROM core.fct_orders
    WHERE barcode IS NOT NULL
      AND TRIM(barcode) <> ''
    GROUP BY TRIM(barcode)
)
INSERT INTO mart.dim_sku (
    barcode,
    supplier_article,
    subject_name,
    brand,
    title,
    abc_group,
    available_quantity,
    recommended_supply_30d,
    avg_rating,
    photos_count,
    has_video,
    orders_count,
    feedbacks_count,
    negative_feedbacks_count,
    negative_share_pct
)
SELECT
    sku.barcode,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN NULL ELSE products.supplier_article END AS supplier_article,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN 'Общие расходы магазина' ELSE COALESCE(products.subject_name, cards.subject_name) END AS subject_name,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN NULL ELSE COALESCE(products.brand, cards.brand) END AS brand,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN NULL ELSE COALESCE(products.title, cards.title) END AS title,
    abc.abc_group,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN 0 ELSE COALESCE(stocks.available_quantity, 0) END AS available_quantity,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN 0 ELSE COALESCE(stocks.recommended_supply_30d, 0) END AS recommended_supply_30d,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN NULL ELSE feedback.avg_rating END AS avg_rating,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN NULL ELSE content.photos_count END AS photos_count,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN NULL ELSE content.has_video END AS has_video,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN 0 ELSE COALESCE(orders.orders_count, 0) END AS orders_count,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN 0 ELSE COALESCE(feedback.feedbacks_count, 0) END AS feedbacks_count,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN 0 ELSE COALESCE(feedback.negative_feedbacks_count, 0) END AS negative_feedbacks_count,
    CASE WHEN sku.barcode = 'NO_SKU'
        THEN NULL ELSE COALESCE(feedback.negative_share_pct, 0) END AS negative_share_pct
FROM sku_list AS sku
LEFT JOIN abc_metrics AS abc ON abc.barcode = sku.barcode
LEFT JOIN product_metrics AS products ON products.barcode = sku.barcode
LEFT JOIN core.dim_content_cards AS cards
    ON cards.nm_id = products.nm_id
LEFT JOIN mart.stocks_and_turnover AS stocks ON stocks.barcode = sku.barcode
LEFT JOIN feedback_metrics AS feedback ON feedback.barcode = sku.barcode
LEFT JOIN content_metrics AS content ON content.barcode = sku.barcode
LEFT JOIN order_metrics AS orders ON orders.barcode = sku.barcode;

DO $$
DECLARE
    dim_sku_rows BIGINT;
    unique_fact_skus BIGINT;
    duplicate_barcodes BIGINT;
BEGIN
    SELECT COUNT(*) INTO dim_sku_rows FROM mart.dim_sku;
    SELECT COUNT(DISTINCT barcode) INTO unique_fact_skus
    FROM mart.fct_sales_pnl_daily_sku;
    SELECT COUNT(*) INTO duplicate_barcodes
    FROM (
        SELECT barcode
        FROM mart.dim_sku
        GROUP BY barcode
        HAVING COUNT(*) > 1
    ) AS duplicates;

    IF dim_sku_rows <> unique_fact_skus THEN
        RAISE EXCEPTION 'mart.dim_sku row count (%) differs from unique fact barcodes (%)',
            dim_sku_rows, unique_fact_skus;
    END IF;

    IF duplicate_barcodes <> 0 THEN
        RAISE EXCEPTION 'mart.dim_sku contains % duplicate barcodes', duplicate_barcodes;
    END IF;
END
$$;

COMMENT ON TABLE mart.dim_sku IS
    'Справочник уникальных SKU для витрин; NO_SKU обозначает общие расходы магазина.';

ALTER TABLE mart.dim_sku OWNER TO wb_user;
