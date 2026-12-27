CREATE OR REPLACE VIEW mart.v_all_sales_pnl_daily AS
WITH wb AS (
    SELECT
        'WB'::TEXT AS marketplace,
        pnl.sale_date,
        COALESCE(sku.nm_id::TEXT, pnl.barcode) AS item_key,
        pnl.barcode,
        COALESCE(sku.nm_id::TEXT, cards.vendor_code) AS offer_id,
        cards.title AS product_name,
        pnl.buyout_qty AS sold_qty,
        pnl.return_qty,
        pnl.net_revenue,
        pnl.cogs_rub,
        pnl.commission_rub,
        pnl.logistics_rub,
        pnl.storage_rub
            + pnl.penalty_rub
            + pnl.acceptance_rub AS other_fees_rub,
        pnl.marginal_profit,
        pnl.margin_percent
    FROM mart.fct_sales_pnl_daily_sku AS pnl
    LEFT JOIN mart.dim_sku AS sku
        ON sku.barcode = pnl.barcode
    LEFT JOIN mart.dim_cards AS cards
        ON cards.nm_id = sku.nm_id
),
ozon AS (
    SELECT
        'Ozon'::TEXT AS marketplace,
        pnl.accrual_date AS sale_date,
        pnl.sku::TEXT AS item_key,
        cards.barcode,
        cards.offer_id,
        cards.name AS product_name,
        pnl.sold_qty,
        pnl.return_qty,
        pnl.gross_sales_rub AS net_revenue,
        pnl.cogs_rub,
        pnl.commission_rub,
        pnl.logistics_rub,
        pnl.other_fees_rub - pnl.coinvestment_rub AS other_fees_rub,
        pnl.marginal_profit,
        pnl.margin_percent
    FROM mart.ozon_fct_sales_pnl_daily_sku AS pnl
    LEFT JOIN mart.ozon_dim_cards AS cards
        ON cards.sku = pnl.sku
)
SELECT * FROM wb
UNION ALL
SELECT * FROM ozon;
