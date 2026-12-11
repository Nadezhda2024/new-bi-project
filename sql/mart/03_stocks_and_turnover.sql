-- Создаём витрину остатков и оборачиваемости товаров.
CREATE TABLE IF NOT EXISTS mart.stocks_and_turnover (
    barcode TEXT PRIMARY KEY,
    nm_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    snapshot_date DATE,
    available_quantity BIGINT NOT NULL,
    in_way_to_client BIGINT NOT NULL,
    in_way_from_client BIGINT NOT NULL,
    quantity_full BIGINT NOT NULL,
    cost_price NUMERIC(14, 2),
    capitalization_at_cost NUMERIC(16, 2) NOT NULL,
    average_daily_orders NUMERIC(16, 4) NOT NULL,
    stock_days NUMERIC(16, 2),
    projected_stockout_date DATE,
    recommended_supply_30d BIGINT NOT NULL
);

ALTER TABLE mart.stocks_and_turnover
ALTER COLUMN cost_price TYPE NUMERIC(14, 2)
USING cost_price::NUMERIC(14, 2);

-- Пересобираем витрину полностью.
TRUNCATE TABLE mart.stocks_and_turnover;

-- Берём последний снимок, агрегируем остатки и считаем темп заказов.
WITH snapshot_date_cte AS (
    SELECT MAX(snapshot_date) AS snapshot_date
    FROM core.fct_stocks
),
stocks_cte AS (
    SELECT
        stocks.barcode,
        SUM(COALESCE(stocks.quantity, 0)) AS available_quantity,
        SUM(COALESCE(stocks.in_way_to_client, 0)) AS in_way_to_client,
        SUM(COALESCE(stocks.in_way_from_client, 0)) AS in_way_from_client,
        SUM(COALESCE(stocks.quantity_full, 0)) AS quantity_full,
        MAX(stocks.cost_price) AS cost_price,
        COALESCE(SUM(
            COALESCE(stocks.quantity_full, 0) * COALESCE(stocks.cost_price, 0)
        ), 0) AS capitalization_at_cost
    FROM core.fct_stocks AS stocks
    JOIN snapshot_date_cte AS latest USING (snapshot_date)
    WHERE stocks.barcode IS NOT NULL
      AND TRIM(stocks.barcode) <> ''
    GROUP BY stocks.barcode
),
orders_period_cte AS (
    SELECT
        MIN(order_date::DATE) AS first_order_date,
        MAX(order_date::DATE) AS last_order_date
    FROM core.fct_orders
    WHERE order_date IS NOT NULL
),
orders_cte AS (
    SELECT
        barcode,
        COUNT(*) AS order_count
    FROM core.fct_orders
    WHERE barcode IS NOT NULL
      AND TRIM(barcode) <> ''
      AND is_cancel IS NOT TRUE
    GROUP BY barcode
),
product_metrics AS (
    SELECT
        product.barcode,
        product.nm_id,
        product.supplier_article,
        product.subject_name,
        snapshot.snapshot_date,
        COALESCE(stock.available_quantity, 0) AS available_quantity,
        COALESCE(stock.in_way_to_client, 0) AS in_way_to_client,
        COALESCE(stock.in_way_from_client, 0) AS in_way_from_client,
        COALESCE(stock.quantity_full, 0) AS quantity_full,
        stock.cost_price,
        COALESCE(stock.capitalization_at_cost, 0) AS capitalization_at_cost,
        COALESCE(orders.order_count, 0)::NUMERIC
            / NULLIF(period.last_order_date - period.first_order_date + 1, 0)
            AS average_daily_orders
    FROM core.dim_products AS product
    CROSS JOIN snapshot_date_cte AS snapshot
    CROSS JOIN orders_period_cte AS period
    LEFT JOIN stocks_cte AS stock USING (barcode)
    LEFT JOIN orders_cte AS orders USING (barcode)
),
turnover_metrics AS (
    SELECT
        product_metrics.*,
        CASE WHEN average_daily_orders > 0
            THEN ROUND(quantity_full / average_daily_orders, 2)
        END AS stock_days,
        CASE WHEN snapshot_date IS NOT NULL AND average_daily_orders > 0
            THEN snapshot_date + CEIL(quantity_full / average_daily_orders)::INTEGER
        END AS projected_stockout_date,
        CASE WHEN average_daily_orders > 0
            THEN GREATEST(CEIL(average_daily_orders * 30 - quantity_full), 0)::BIGINT
            ELSE 0
        END AS recommended_supply_30d
    FROM product_metrics
)
INSERT INTO mart.stocks_and_turnover (
    barcode,
    nm_id,
    supplier_article,
    subject_name,
    snapshot_date,
    available_quantity,
    in_way_to_client,
    in_way_from_client,
    quantity_full,
    cost_price,
    capitalization_at_cost,
    average_daily_orders,
    stock_days,
    projected_stockout_date,
    recommended_supply_30d
)
SELECT
    barcode,
    nm_id,
    supplier_article,
    subject_name,
    snapshot_date,
    available_quantity,
    in_way_to_client,
    in_way_from_client,
    quantity_full,
    cost_price,
    capitalization_at_cost,
    COALESCE(average_daily_orders, 0) AS average_daily_orders,
    stock_days,
    projected_stockout_date,
    recommended_supply_30d
FROM turnover_metrics;

-- Описываем назначение витрины и её полей.
COMMENT ON TABLE mart.stocks_and_turnover IS 'Остатки, стоимость запасов и прогноз пополнения.';
COMMENT ON COLUMN mart.stocks_and_turnover.barcode IS 'Штрихкод товара.';
COMMENT ON COLUMN mart.stocks_and_turnover.nm_id IS 'Артикул товара Wildberries.';
COMMENT ON COLUMN mart.stocks_and_turnover.supplier_article IS 'Артикул продавца.';
COMMENT ON COLUMN mart.stocks_and_turnover.subject_name IS 'Название предмета товара.';
COMMENT ON COLUMN mart.stocks_and_turnover.snapshot_date IS 'Последняя дата снимка остатков.';
COMMENT ON COLUMN mart.stocks_and_turnover.available_quantity IS 'Количество, доступное к продаже.';
COMMENT ON COLUMN mart.stocks_and_turnover.in_way_to_client IS 'Количество в пути к клиенту.';
COMMENT ON COLUMN mart.stocks_and_turnover.in_way_from_client IS 'Количество в пути от клиента.';
COMMENT ON COLUMN mart.stocks_and_turnover.quantity_full IS 'Общее количество с учётом перемещения.';
COMMENT ON COLUMN mart.stocks_and_turnover.cost_price IS 'Себестоимость единицы товара.';
COMMENT ON COLUMN mart.stocks_and_turnover.capitalization_at_cost IS 'Стоимость остатков по себестоимости.';
COMMENT ON COLUMN mart.stocks_and_turnover.average_daily_orders IS 'Среднее число заказов в день за весь период.';
COMMENT ON COLUMN mart.stocks_and_turnover.stock_days IS 'Расчётное количество дней до исчерпания остатка.';
COMMENT ON COLUMN mart.stocks_and_turnover.projected_stockout_date IS 'Прогнозная дата исчерпания остатка.';
COMMENT ON COLUMN mart.stocks_and_turnover.recommended_supply_30d IS 'Рекомендуемое пополнение на 30 дней.';

-- Передаём владение таблицей пользователю витрин.
ALTER TABLE mart.stocks_and_turnover OWNER TO wb_user;
