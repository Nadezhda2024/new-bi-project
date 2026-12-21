CREATE OR REPLACE VIEW mart.v_all_stocks_daily AS
SELECT
    'WB'::TEXT AS marketplace,
    snapshot_date,
    warehouse_id,
    barcode AS item_key,
    quantity AS available_stock,
    in_way_to_client,
    in_way_from_client
FROM mart.fct_stocks_daily_sku

UNION ALL

SELECT
    'Ozon'::TEXT AS marketplace,
    snapshot_date,
    warehouse_id,
    sku::TEXT AS item_key,
    available_stock_count AS available_stock,
    transit_stock_count AS in_way_to_client,
    return_from_customer_stock_count AS in_way_from_client
FROM mart.ozon_fct_stocks_daily_sku;
