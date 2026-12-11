-- Создаём таблицу фактов заказов для аналитики и расчёта юнит-экономики.
CREATE TABLE IF NOT EXISTS core.fct_orders (
    srid TEXT PRIMARY KEY,
    order_date TIMESTAMP,
    last_change_date TIMESTAMP,
    barcode TEXT,
    nm_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    tech_size TEXT,
    warehouse_name TEXT,
    region_name TEXT,
    total_price NUMERIC(12, 2),
    discount_percent INTEGER,
    price_with_disc NUMERIC(12, 2),
    finished_price NUMERIC(12, 2),
    is_cancel BOOLEAN,
    cancel_date TIMESTAMP,
    cost_price NUMERIC(14, 2)
);

ALTER TABLE core.fct_orders
ALTER COLUMN cost_price TYPE NUMERIC(14, 2)
USING cost_price::NUMERIC(14, 2);

-- Очищаем таблицу перед полной загрузкой.
TRUNCATE TABLE core.fct_orders;

-- Оставляем последнее состояние каждого заказа.
WITH latest_orders AS (
    SELECT DISTINCT ON (TRIM(orders.srid))
        orders.*
    FROM staging.orders AS orders
    WHERE orders.srid IS NOT NULL
      AND TRIM(orders.srid) <> ''
    ORDER BY TRIM(orders.srid), orders.last_change_date DESC NULLS LAST
)
INSERT INTO core.fct_orders (
    srid,
    order_date,
    last_change_date,
    barcode,
    nm_id,
    supplier_article,
    subject_name,
    tech_size,
    warehouse_name,
    region_name,
    total_price,
    discount_percent,
    price_with_disc,
    finished_price,
    is_cancel,
    cancel_date,
    cost_price
)
SELECT
    TRIM(orders.srid) AS srid,
    orders.date AS order_date,
    orders.last_change_date,
    TRIM(orders.barcode) AS barcode,
    orders.nm_id,
    COALESCE(NULLIF(TRIM(orders.supplier_article), ''), products.supplier_article)
        AS supplier_article,
    COALESCE(NULLIF(TRIM(orders.subject), ''), products.subject_name)
        AS subject_name,
    TRIM(orders.tech_size) AS tech_size,
    TRIM(orders.warehouse_name) AS warehouse_name,
    TRIM(orders.region_name) AS region_name,
    orders.total_price,
    orders.discount_percent,
    orders.price_with_disc,
    orders.finished_price,
    orders.is_cancel,
    orders.cancel_date,
    costs.cost_price
FROM latest_orders AS orders
LEFT JOIN core.dim_products AS products
    ON products.barcode = TRIM(orders.barcode)
LEFT JOIN core.dim_cost_prices AS costs
    ON costs.barcode = TRIM(orders.barcode)
   AND orders.date::DATE BETWEEN costs.valid_from AND costs.valid_to;

-- Выдаём пользователю права на таблицу.
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE core.fct_orders TO wb_user;
