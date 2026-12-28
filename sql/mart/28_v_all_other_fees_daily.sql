CREATE OR REPLACE VIEW mart.v_all_other_fees_daily AS
WITH wb_fees AS (
    SELECT
        'WB'::TEXT AS marketplace,
        pnl.sale_date::DATE AS fee_date,
        COALESCE(sku.nm_id::TEXT, pnl.barcode) AS item_key,
        'Хранение на складе WB'::TEXT AS fee_category,
        pnl.storage_rub::NUMERIC(16, 2) AS fee_amount_rub
    FROM mart.fct_sales_pnl_daily_sku AS pnl
    LEFT JOIN mart.dim_sku AS sku
        ON sku.barcode = pnl.barcode
    WHERE pnl.storage_rub IS NOT NULL

    UNION ALL

    SELECT
        'WB'::TEXT AS marketplace,
        pnl.sale_date::DATE AS fee_date,
        COALESCE(sku.nm_id::TEXT, pnl.barcode) AS item_key,
        'Штрафы WB'::TEXT AS fee_category,
        pnl.penalty_rub::NUMERIC(16, 2) AS fee_amount_rub
    FROM mart.fct_sales_pnl_daily_sku AS pnl
    LEFT JOIN mart.dim_sku AS sku
        ON sku.barcode = pnl.barcode
    WHERE pnl.penalty_rub IS NOT NULL

    UNION ALL

    SELECT
        'WB'::TEXT AS marketplace,
        pnl.sale_date::DATE AS fee_date,
        COALESCE(sku.nm_id::TEXT, pnl.barcode) AS item_key,
        'Платная приёмка WB'::TEXT AS fee_category,
        pnl.acceptance_rub::NUMERIC(16, 2) AS fee_amount_rub
    FROM mart.fct_sales_pnl_daily_sku AS pnl
    LEFT JOIN mart.dim_sku AS sku
        ON sku.barcode = pnl.barcode
    WHERE pnl.acceptance_rub IS NOT NULL
),
ozon_fees AS (
    SELECT
        'Ozon'::TEXT AS marketplace,
        a.accrual_date::DATE AS fee_date,
        COALESCE(NULLIF(a.sku, 0)::TEXT, '0') AS item_key,
        COALESCE(
            NULLIF(BTRIM(t.description), ''),
            NULLIF(BTRIM(t.name), ''),
            'Прочие услуги Ozon'
        ) AS fee_category,
        SUM(a.total_amount)::NUMERIC(16, 2) AS fee_amount_rub
    FROM staging.ozon_accrual_by_day AS a
    LEFT JOIN staging.ozon_accrual_types AS t
        ON t.type_id = a.type_id
    WHERE a.type_id NOT IN (41, 74, 54, 33, 3, 4, 130, 19, 23, 87)
      AND NOT (
          COALESCE(t.description, '') ILIKE '%Комиссия за продажу%'
          OR COALESCE(t.name, '') ILIKE '%Комиссия за продажу%'
          OR COALESCE(t.description, '') ILIKE '%Логистика доставки%'
          OR COALESCE(t.name, '') ILIKE '%Логистика доставки%'
          OR COALESCE(t.description, '') ILIKE '%Возврат%'
          OR COALESCE(t.name, '') ILIKE '%Возврат%'
      )
    GROUP BY
        a.accrual_date,
        COALESCE(NULLIF(a.sku, 0)::TEXT, '0'),
        COALESCE(
            NULLIF(BTRIM(t.description), ''),
            NULLIF(BTRIM(t.name), ''),
            'Прочие услуги Ozon'
        )
)
SELECT
    marketplace,
    fee_date,
    item_key,
    fee_category,
    fee_amount_rub
FROM wb_fees

UNION ALL

SELECT
    marketplace,
    fee_date,
    item_key,
    fee_category,
    fee_amount_rub
FROM ozon_fees;
