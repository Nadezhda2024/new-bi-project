-- Создаём сводный P&L по неделям и за весь период.
CREATE TABLE IF NOT EXISTS mart.pnl_summary (
    week_start DATE,
    week_end DATE,
    is_total BOOLEAN NOT NULL,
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
    profitability_percent NUMERIC(8, 2)
);

-- Пересобираем витрину полностью.
TRUNCATE TABLE mart.pnl_summary;

-- Агрегируем операции по неделям и отдельной строкой за весь период.
WITH financial_lines AS (
    SELECT
        DATE_TRUNC('week', COALESCE(sale_dt, rr_dt, order_dt)::DATE)::DATE AS week_start,
        supplier_oper_name,
        COALESCE(retail_price_with_disc_rub, 0) AS retail_price_with_disc_rub,
        COALESCE(ppvz_for_pay, 0) AS ppvz_for_pay,
        COALESCE(delivery_rub, 0) AS delivery_rub,
        COALESCE(rebill_logistic_cost, 0) AS rebill_logistic_cost,
        COALESCE(storage_fee, 0) AS storage_fee,
        COALESCE(acceptance, 0) AS acceptance,
        COALESCE(penalty, 0) AS penalty,
        COALESCE(deduction, 0) AS deduction,
        COALESCE(acquiring_fee, 0) AS acquiring_fee,
        COALESCE(loyalty_program_fee, 0) AS loyalty_program_fee,
        COALESCE(loyalty_points_deducted, 0) AS loyalty_points_deducted,
        COALESCE(cashbacks_discount, 0) AS cashbacks_discount,
        COALESCE(additional_payment, 0) AS additional_payment,
        COALESCE(loyalty_discount_compensation, 0) AS loyalty_discount_compensation,
        COALESCE(pvz_delivery_return_compensation, 0) AS pvz_delivery_return_compensation,
        COALESCE(cost_price, 0) AS cost_price,
        COALESCE(quantity, 0) AS quantity
    FROM core.fct_financial_reports
),
period_components AS (
    SELECT
        week_start,
        GROUPING(week_start) = 1 AS is_total,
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
    FROM financial_lines
    GROUP BY GROUPING SETS ((week_start), ())
),
report_periods AS (
    SELECT
        CASE WHEN is_total THEN NULL::DATE ELSE week_start END AS week_start,
        CASE WHEN is_total THEN NULL::DATE ELSE week_start + 6 END AS week_end,
        is_total,
        sales_revenue,
        returns_amount,
        net_payout,
        logistics_cost,
        storage_cost,
        acceptance_cost,
        penalties,
        other_deductions,
        additional_payments,
        loyalty_compensation,
        pvz_compensation,
        cost_of_net_buyouts
    FROM period_components
),
profit_metrics AS (
    SELECT
        report_periods.*,
        sales_revenue - returns_amount AS net_revenue,
        sales_revenue - returns_amount - net_payout AS wb_commission,
        net_payout + additional_payments + loyalty_compensation + pvz_compensation
            - logistics_cost - storage_cost - acceptance_cost - penalties
            - other_deductions - cost_of_net_buyouts AS marginal_profit
    FROM report_periods
)
INSERT INTO mart.pnl_summary (
    week_start,
    week_end,
    is_total,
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
    profitability_percent
)
SELECT
    week_start,
    week_end,
    is_total,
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
    ROUND(100 * marginal_profit / NULLIF(net_revenue, 0), 2) AS profitability_percent
FROM profit_metrics;

-- Описываем назначение витрины и её полей.
COMMENT ON TABLE mart.pnl_summary IS 'Еженедельный P&L и итоговые показатели за весь период.';
COMMENT ON COLUMN mart.pnl_summary.week_start IS 'Начало отчётной недели; пусто для итога или операции без даты.';
COMMENT ON COLUMN mart.pnl_summary.week_end IS 'Конец отчётной недели.';
COMMENT ON COLUMN mart.pnl_summary.is_total IS 'Признак строки итога за весь период.';
COMMENT ON COLUMN mart.pnl_summary.sales_revenue IS 'Выручка от продаж.';
COMMENT ON COLUMN mart.pnl_summary.returns_amount IS 'Сумма возвратов.';
COMMENT ON COLUMN mart.pnl_summary.net_revenue IS 'Выручка за вычетом возвратов.';
COMMENT ON COLUMN mart.pnl_summary.net_payout IS 'Чистая сумма к перечислению продавцу.';
COMMENT ON COLUMN mart.pnl_summary.wb_commission IS 'Разница между чистой выручкой и перечислением.';
COMMENT ON COLUMN mart.pnl_summary.logistics_cost IS 'Расходы на логистику за вычетом сторно.';
COMMENT ON COLUMN mart.pnl_summary.storage_cost IS 'Расходы на хранение.';
COMMENT ON COLUMN mart.pnl_summary.acceptance_cost IS 'Расходы на приёмку.';
COMMENT ON COLUMN mart.pnl_summary.penalties IS 'Штрафы.';
COMMENT ON COLUMN mart.pnl_summary.other_deductions IS 'Прочие удержания и комиссии.';
COMMENT ON COLUMN mart.pnl_summary.additional_payments IS 'Дополнительные выплаты.';
COMMENT ON COLUMN mart.pnl_summary.loyalty_compensation IS 'Компенсация скидки по программе лояльности.';
COMMENT ON COLUMN mart.pnl_summary.pvz_compensation IS 'Возмещение за выдачу и возврат на ПВЗ.';
COMMENT ON COLUMN mart.pnl_summary.cost_of_net_buyouts IS 'Себестоимость продаж за вычетом возвратов.';
COMMENT ON COLUMN mart.pnl_summary.marginal_profit IS 'Маржинальная прибыль после расходов и себестоимости.';
COMMENT ON COLUMN mart.pnl_summary.profitability_percent IS 'Маржинальная прибыль как доля чистой выручки.';

-- Передаём владение таблицей пользователю витрин.
ALTER TABLE mart.pnl_summary OWNER TO wb_user;
