DROP TABLE IF EXISTS mart.fct_stocks_daily_sku CASCADE;

CREATE TABLE mart.fct_stocks_daily_sku (
    snapshot_date DATE NOT NULL REFERENCES mart.dim_date (date_id),
    barcode TEXT NOT NULL REFERENCES mart.dim_sku (barcode),
    warehouse_id INTEGER NOT NULL REFERENCES mart.dim_warehouses (warehouse_id),
    model TEXT NOT NULL CHECK (model IN ('FBO', 'FBS', 'UNKNOWN')),
    quantity BIGINT NOT NULL,
    in_way_to_client BIGINT NOT NULL,
    in_way_from_client BIGINT NOT NULL,
    stock_value_rub NUMERIC(16, 2) NOT NULL,
    PRIMARY KEY (snapshot_date, barcode, warehouse_id, model)
);

TRUNCATE TABLE mart.fct_stocks_daily_sku CASCADE;

WITH normalized_stocks AS (
    SELECT
        stocks.snapshot_date,
        COALESCE(sku.barcode, 'UNKNOWN') AS barcode,
        warehouse.warehouse_id AS warehouse_id,
        CASE LOWER(BTRIM(stocks.stock_type))
            WHEN 'wb' THEN 'FBO'
            WHEN 'seller' THEN 'FBS'
            ELSE 'UNKNOWN'
        END AS model,
        COALESCE(stocks.quantity, 0) AS quantity,
        COALESCE(stocks.in_way_to_client, 0) AS in_way_to_client,
        COALESCE(stocks.in_way_from_client, 0) AS in_way_from_client,
        COALESCE(sku.current_cost_price, 0) AS current_cost_price
    FROM core.fct_stocks AS stocks
    LEFT JOIN mart.dim_sku AS sku
        ON sku.barcode = NULLIF(BTRIM(stocks.barcode), '')
    LEFT JOIN mart.dim_warehouses AS warehouse
        ON warehouse.warehouse_name =
            NULLIF(BTRIM(stocks.warehouse_name), '')
)
INSERT INTO mart.fct_stocks_daily_sku (
    snapshot_date, barcode, warehouse_id, model, quantity, in_way_to_client,
    in_way_from_client, stock_value_rub
)
SELECT
    snapshot_date,
    barcode,
    warehouse_id,
    model,
    SUM(quantity),
    SUM(in_way_to_client),
    SUM(in_way_from_client),
    SUM(quantity * current_cost_price)
FROM normalized_stocks
GROUP BY snapshot_date, barcode, warehouse_id, model;
