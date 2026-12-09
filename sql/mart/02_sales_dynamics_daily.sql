-- Создаём ежедневную витрину заказов и финансовых показателей по предметам.
CREATE TABLE IF NOT EXISTS mart.sales_dynamics_daily (
    operation_date DATE,
    subject_name TEXT,
    order_count BIGINT NOT NULL,
    orders_amount NUMERIC(16, 2) NOT NULL,
    sales_revenue NUMERIC(16, 2) NOT NULL,
    returns_amount NUMERIC(16, 2) NOT NULL,
    net_revenue NUMERIC(16, 2) NOT NULL,
    net_payout NUMERIC(16, 2) NOT NULL,
    wb_commission NUMERIC(16, 2) NOT NULL,
    logistics_cost NUMERIC(16, 2) NOT NULL,
    storage_cost NUMERIC(16, 2) NOT NULL,
    acceptance_cost NUMERIC(16, 2) NOT NULL,
    penalties NUMERIC(16, 2) NOT NULL,
    other_deductions NUMERIC(16, 2) NOT NULL,
    additional_payments NUMERIC(16, 2) NOT NULL,
    loyalty_compensation NUMERIC(16, 2) NOT NULL,
    pvz_compensation NUMERIC(16, 2) NOT NULL,
    cost_of_net_buyouts NUMERIC(16, 2) NOT NULL,
    marginal_profit NUMERIC(16, 2) NOT NULL,
    margin_percent NUMERIC(8, 2),
    orders_avg_7d NUMERIC(16, 2) NOT NULL DEFAULT 0,
    previous_day_net_revenue NUMERIC(16, 2)
);

ALTER TABLE mart.sales_dynamics_daily
    ADD COLUMN IF NOT EXISTS orders_avg_7d NUMERIC(16, 2) NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS previous_day_net_revenue NUMERIC(16, 2);

-- Пересобираем витрину полностью.
TRUNCATE TABLE mart.sales_dynamics_daily;

-- Объединяем ежедневные заказы и финансы, затем рассчитываем итоги и динамику.
WITH orders_cte AS (
    SELECT
        order_date::DATE AS event_date,
        subject_name,
        COUNT(*) AS orders_qty,
        COALESCE(SUM(total_price), 0) AS orders_amount,
        0::NUMERIC AS sales_revenue,
        0::NUMERIC AS returns_amount,
        0::NUMERIC AS net_payout,
        0::NUMERIC AS logistics_cost,
        0::NUMERIC AS storage_cost,
        0::NUMERIC AS acceptance_cost,
        0::NUMERIC AS penalties,
        0::NUMERIC AS other_deductions,
        0::NUMERIC AS additional_payments,
        0::NUMERIC AS loyalty_compensation,
        0::NUMERIC AS pvz_compensation,
        0::NUMERIC AS cost_of_net_buyouts
    FROM core.fct_orders
    GROUP BY order_date::DATE, subject_name
),
sales_fin_cte AS (
    SELECT
        COALESCE(sale_dt, rr_dt, order_dt)::DATE AS event_date,
        subject_name,
        0::BIGINT AS orders_qty,
        0::NUMERIC AS orders_amount,
        COALESCE(SUM(ABS(retail_price_with_disc_rub))
            FILTER (WHERE supplier_oper_name = 'Продажа'), 0) AS sales_revenue,
        COALESCE(SUM(ABS(retail_price_with_disc_rub))
            FILTER (WHERE supplier_oper_name = 'Возврат'), 0) AS returns_amount,
        COALESCE(SUM(
            CASE
                WHEN supplier_oper_name = 'Продажа' THEN ABS(ppvz_for_pay)
                WHEN supplier_oper_name = 'Возврат' THEN -ABS(ppvz_for_pay)
                WHEN supplier_oper_name = 'Корректировка эквайринга' THEN ppvz_for_pay
                ELSE 0
            END
        ), 0) AS net_payout,
        COALESCE(SUM(
            CASE WHEN supplier_oper_name IN ('Доставка', 'Логистика')
                THEN delivery_rub ELSE 0 END
        ), 0) - COALESCE(SUM(rebill_logistic_cost), 0) AS logistics_cost,
        COALESCE(SUM(
            CASE WHEN supplier_oper_name = 'Хранение' THEN storage_fee ELSE 0 END
        ), 0) AS storage_cost,
        COALESCE(SUM(acceptance), 0) AS acceptance_cost,
        COALESCE(SUM(
            CASE WHEN supplier_oper_name = 'Штраф' THEN penalty ELSE 0 END
        ), 0) AS penalties,
        COALESCE(SUM(
            CASE WHEN supplier_oper_name = 'Удержание' THEN deduction ELSE 0 END
            + acquiring_fee
            + loyalty_program_fee
            + loyalty_points_deducted
            + cashbacks_discount
        ), 0) AS other_deductions,
        COALESCE(SUM(additional_payment), 0) AS additional_payments,
        COALESCE(SUM(
            CASE
                WHEN supplier_oper_name = 'Компенсация скидки по программе лояльности'
                    THEN loyalty_discount_compensation
                ELSE 0
            END
        ), 0) AS loyalty_compensation,
        COALESCE(SUM(pvz_delivery_return_compensation), 0) AS pvz_compensation,
        COALESCE(SUM(
            CASE WHEN supplier_oper_name = 'Продажа'
                THEN cost_price * ABS(quantity) ELSE 0 END
        ), 0) - COALESCE(SUM(
            CASE WHEN supplier_oper_name = 'Возврат'
                THEN cost_price * ABS(quantity) ELSE 0 END
        ), 0) AS cost_of_net_buyouts
    FROM core.fct_financial_reports
    GROUP BY COALESCE(sale_dt, rr_dt, order_dt)::DATE, subject_name
),
daily_rows AS (
    SELECT
        event_date, subject_name, orders_qty, orders_amount, sales_revenue,
        returns_amount, net_payout, logistics_cost, storage_cost, acceptance_cost,
        penalties, other_deductions, additional_payments, loyalty_compensation,
        pvz_compensation, cost_of_net_buyouts
    FROM orders_cte
    UNION ALL
    SELECT
        event_date, subject_name, orders_qty, orders_amount, sales_revenue,
        returns_amount, net_payout, logistics_cost, storage_cost, acceptance_cost,
        penalties, other_deductions, additional_payments, loyalty_compensation,
        pvz_compensation, cost_of_net_buyouts
    FROM sales_fin_cte
),
daily_metrics AS (
    SELECT
        event_date,
        subject_name,
        SUM(orders_qty) AS orders_qty,
        SUM(orders_amount) AS orders_amount,
        SUM(sales_revenue) AS sales_revenue,
        SUM(returns_amount) AS returns_amount,
        SUM(net_payout) AS net_payout,
        SUM(logistics_cost) AS logistics_cost,
        SUM(storage_cost) AS storage_cost,
        SUM(acceptance_cost) AS acceptance_cost,
        SUM(penalties) AS penalties,
        SUM(other_deductions) AS other_deductions,
        SUM(additional_payments) AS additional_payments,
        SUM(loyalty_compensation) AS loyalty_compensation,
        SUM(pvz_compensation) AS pvz_compensation,
        SUM(cost_of_net_buyouts) AS cost_of_net_buyouts
    FROM daily_rows
    GROUP BY event_date, subject_name
),
profit_metrics AS (
    SELECT
        daily_metrics.*,
        sales_revenue - returns_amount AS net_revenue,
        sales_revenue - returns_amount - net_payout AS wb_commission,
        net_payout + additional_payments + loyalty_compensation + pvz_compensation
            - logistics_cost - storage_cost - acceptance_cost - penalties
            - other_deductions - cost_of_net_buyouts AS marginal_profit
    FROM daily_metrics
),
window_metrics AS (
    SELECT
        profit_metrics.*,
        AVG(orders_qty) OVER (
            PARTITION BY subject_name
            ORDER BY event_date
            ROWS BETWEEN 6 PRECEDING AND CURRENT ROW
        ) AS orders_avg_7d,
        LAG(net_revenue) OVER (
            PARTITION BY subject_name
            ORDER BY event_date
        ) AS previous_day_net_revenue
    FROM profit_metrics
)
INSERT INTO mart.sales_dynamics_daily (
    operation_date,
    subject_name,
    order_count,
    orders_amount,
    sales_revenue,
    returns_amount,
    net_revenue,
    net_payout,
    wb_commission,
    logistics_cost,
    storage_cost,
    acceptance_cost,
    penalties,
    other_deductions,
    additional_payments,
    loyalty_compensation,
    pvz_compensation,
    cost_of_net_buyouts,
    marginal_profit,
    margin_percent,
    orders_avg_7d,
    previous_day_net_revenue
)
SELECT
    event_date,
    subject_name,
    orders_qty,
    orders_amount,
    sales_revenue,
    returns_amount,
    net_revenue,
    net_payout,
    wb_commission,
    logistics_cost,
    storage_cost,
    acceptance_cost,
    penalties,
    other_deductions,
    additional_payments,
    loyalty_compensation,
    pvz_compensation,
    cost_of_net_buyouts,
    marginal_profit,
    ROUND(100 * marginal_profit / NULLIF(net_revenue, 0), 2) AS margin_percent,
    orders_avg_7d,
    previous_day_net_revenue
FROM window_metrics;

-- Описываем назначение витрины и её полей.
COMMENT ON TABLE mart.sales_dynamics_daily IS 'Ежедневная динамика заказов и финансовых операций.';
COMMENT ON COLUMN mart.sales_dynamics_daily.operation_date IS 'Дата заказа или финансовой операции.';
COMMENT ON COLUMN mart.sales_dynamics_daily.subject_name IS 'Название предмета товара.';
COMMENT ON COLUMN mart.sales_dynamics_daily.order_count IS 'Количество заказов.';
COMMENT ON COLUMN mart.sales_dynamics_daily.orders_amount IS 'Сумма заказов до скидок.';
COMMENT ON COLUMN mart.sales_dynamics_daily.sales_revenue IS 'Выручка от продаж.';
COMMENT ON COLUMN mart.sales_dynamics_daily.returns_amount IS 'Сумма возвратов.';
COMMENT ON COLUMN mart.sales_dynamics_daily.net_revenue IS 'Выручка за вычетом возвратов.';
COMMENT ON COLUMN mart.sales_dynamics_daily.net_payout IS 'Чистая сумма к перечислению продавцу.';
COMMENT ON COLUMN mart.sales_dynamics_daily.wb_commission IS 'Разница между чистой выручкой и перечислением.';
COMMENT ON COLUMN mart.sales_dynamics_daily.logistics_cost IS 'Расходы на логистику за вычетом сторно.';
COMMENT ON COLUMN mart.sales_dynamics_daily.storage_cost IS 'Расходы на хранение.';
COMMENT ON COLUMN mart.sales_dynamics_daily.acceptance_cost IS 'Расходы на приёмку.';
COMMENT ON COLUMN mart.sales_dynamics_daily.penalties IS 'Штрафы.';
COMMENT ON COLUMN mart.sales_dynamics_daily.other_deductions IS 'Прочие удержания и комиссии.';
COMMENT ON COLUMN mart.sales_dynamics_daily.additional_payments IS 'Дополнительные выплаты.';
COMMENT ON COLUMN mart.sales_dynamics_daily.loyalty_compensation IS 'Компенсация скидки по программе лояльности.';
COMMENT ON COLUMN mart.sales_dynamics_daily.pvz_compensation IS 'Возмещение за выдачу и возврат на ПВЗ.';
COMMENT ON COLUMN mart.sales_dynamics_daily.cost_of_net_buyouts IS 'Себестоимость продаж за вычетом возвратов.';
COMMENT ON COLUMN mart.sales_dynamics_daily.marginal_profit IS 'Маржинальная прибыль за день.';
COMMENT ON COLUMN mart.sales_dynamics_daily.margin_percent IS 'Маржинальная прибыль как доля чистой выручки.';
COMMENT ON COLUMN mart.sales_dynamics_daily.orders_avg_7d IS 'Скользящее среднее заказов по последним семи датам наблюдений.';
COMMENT ON COLUMN mart.sales_dynamics_daily.previous_day_net_revenue IS 'Чистая выручка предыдущей даты по предмету.';

-- Передаём владение таблицей пользователю витрин.
ALTER TABLE mart.sales_dynamics_daily OWNER TO wb_user;
