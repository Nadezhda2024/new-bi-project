DROP TABLE IF EXISTS core.fct_stock_history_metrics CASCADE;

CREATE TABLE core.fct_stock_history_metrics (
    period_start DATE NOT NULL,
    period_end DATE NOT NULL,
    nm_id BIGINT,
    chrt_id BIGINT,
    barcode TEXT,
    supplier_article TEXT,
    title TEXT,
    subject_name TEXT,
    brand_name TEXT,
    tech_size TEXT,
    warehouse_name TEXT,
    availability TEXT,
    order_count INTEGER,
    order_sum NUMERIC(14, 2),
    buyout_count INTEGER,
    buyout_sum NUMERIC(14, 2),
    buyout_percent NUMERIC(8, 2),
    avg_orders_count_per_day NUMERIC(10, 2),
    avg_orders_count_total NUMERIC(10, 2),
    quantity INTEGER,
    stock_amount NUMERIC(14, 2),
    stock_first_fixed_date TEXT,
    current_stock_turnover TEXT,
    average_stock_turnover TEXT,
    in_way_to_client INTEGER,
    in_way_from_client INTEGER,
    current_price_with_discount NUMERIC(14, 2),
    stock_absence_time TEXT,
    PRIMARY KEY (
        period_start, period_end, nm_id, tech_size, warehouse_name
    )
);

INSERT INTO core.fct_stock_history_metrics (
    period_start, period_end, nm_id, chrt_id, barcode, supplier_article,
    title, subject_name, brand_name, tech_size, warehouse_name, availability,
    order_count, order_sum, buyout_count, buyout_sum, buyout_percent,
    avg_orders_count_per_day, avg_orders_count_total, quantity, stock_amount,
    stock_first_fixed_date, current_stock_turnover, average_stock_turnover,
    in_way_to_client, in_way_from_client, current_price_with_discount,
    stock_absence_time
)
SELECT
    history.period_start,
    history.period_end,
    history.nm_id,
    sku.chrt_id,
    sku.barcode,
    history.supplier_article,
    history.title,
    history.subject_name,
    history.brand_name,
    COALESCE(sku.tech_size, history.tech_size),
    history.warehouse_name,
    history.availability,
    history.order_count,
    history.order_sum,
    history.buyout_count,
    history.buyout_sum,
    history.buyout_percent,
    history.avg_orders_count_per_day,
    history.avg_orders_count_total,
    history.quantity,
    history.stock_amount,
    history.stock_first_fixed_date,
    history.current_stock_turnover,
    history.average_stock_turnover,
    history.in_way_to_client,
    history.in_way_from_client,
    history.current_price_with_discount,
    history.stock_absence_time
FROM staging.raw_stock_history_metrics AS history
LEFT JOIN LATERAL (
    SELECT dim_sku.barcode, dim_sku.chrt_id, dim_sku.tech_size
    FROM core.dim_sku AS dim_sku
    WHERE dim_sku.nm_id = history.nm_id
      AND (
          dim_sku.tech_size = history.tech_size
          OR (
              history.tech_size = '-'
              AND dim_sku.tech_size = '0'
          )
      )
    ORDER BY dim_sku.barcode
    LIMIT 1
) AS sku ON TRUE;
