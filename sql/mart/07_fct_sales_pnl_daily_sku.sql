DROP TABLE IF EXISTS mart.fct_sales_pnl_daily_sku CASCADE;

CREATE TABLE mart.fct_sales_pnl_daily_sku (
    sale_date DATE NOT NULL REFERENCES mart.dim_date (date_id),
    barcode TEXT NOT NULL REFERENCES mart.dim_sku (barcode),
    buyout_qty BIGINT NOT NULL,
    return_qty BIGINT NOT NULL,
    net_revenue NUMERIC(16, 2) NOT NULL,
    cogs_rub NUMERIC(16, 2) NOT NULL,
    commission_rub NUMERIC(16, 2) NOT NULL,
    logistics_rub NUMERIC(16, 2) NOT NULL,
    storage_rub NUMERIC(16, 2) NOT NULL,
    penalty_rub NUMERIC(16, 2) NOT NULL,
    acceptance_rub NUMERIC(16, 2) NOT NULL,
    marginal_profit NUMERIC(16, 2) NOT NULL,
    margin_percent NUMERIC(8, 2),
    PRIMARY KEY (sale_date, barcode)
);

TRUNCATE TABLE mart.fct_sales_pnl_daily_sku CASCADE;

WITH dated_reports AS (
    SELECT
        reports.*,
        COALESCE(
            NULLIF(BTRIM(reports.sale_date), '')::DATE,
            NULLIF(BTRIM(reports.rr_dt), '')::DATE,
            NULLIF(BTRIM(reports.order_date), '')::DATE
        ) AS operation_date
    FROM core.fct_financial_reports AS reports
),
financial_lines AS (
    SELECT
        CASE
            -- Assign late-posted report lines to their settlement-period start.
            WHEN reports.date_from IS NOT NULL
             AND reports.operation_date < reports.date_from
                THEN reports.date_from
            ELSE reports.operation_date
        END AS sale_date,
        COALESCE(sku.barcode, 'UNKNOWN') AS barcode,
        reports.supplier_oper_name,
        ABS(COALESCE(reports.quantity, 0)) AS quantity,
        COALESCE(reports.retail_price_with_disc_rub, 0) AS retail_price,
        COALESCE(reports.ppvz_for_pay, 0) AS ppvz_for_pay,
        COALESCE(reports.delivery_rub, 0) AS delivery_rub,
        COALESCE(reports.rebill_logistic_cost, 0) AS rebill_logistic_cost,
        COALESCE(reports.storage_fee, 0) AS storage_fee,
        COALESCE(reports.penalty_rub, 0) AS penalty_rub,
        COALESCE(reports.acceptance_fee, 0) AS acceptance_fee,
        COALESCE(reports.deduction, 0) AS deduction,
        COALESCE(reports.loyalty_program_fee, 0) AS loyalty_program_fee,
        COALESCE(reports.loyalty_points_deducted, 0) AS loyalty_points_deducted,
        COALESCE(reports.cashbacks_discount, 0) AS cashbacks_discount,
        COALESCE(reports.additional_payment, 0) AS additional_payment,
        COALESCE(reports.loyalty_discount_compensation, 0) AS loyalty_discount_compensation,
        COALESCE(reports.pvz_delivery_return_compensation, 0) AS pvz_compensation,
        COALESCE(prices.cost_price, 0) AS cost_price
    FROM dated_reports AS reports
    LEFT JOIN mart.dim_sku AS sku
        ON sku.barcode = NULLIF(BTRIM(reports.barcode), '')
    LEFT JOIN core.dim_cost_prices AS prices
        ON prices.barcode = NULLIF(BTRIM(reports.barcode), '')
       AND reports.operation_date BETWEEN prices.valid_from AND prices.valid_to
       AND (
           reports.supplier_oper_name IN ('Продажа', 'Возврат')
           OR COALESCE(reports.quantity, 0) > 0
       )
    WHERE reports.operation_date IS NOT NULL
),
components AS (
    SELECT
        sale_date,
        barcode,
        COALESCE(SUM(quantity) FILTER (
            WHERE supplier_oper_name = 'Продажа'
        ), 0) AS buyout_qty,
        COALESCE(SUM(quantity) FILTER (
            WHERE supplier_oper_name = 'Возврат'
        ), 0) AS return_qty,
        COALESCE(SUM(ABS(retail_price)) FILTER (
            WHERE supplier_oper_name = 'Продажа'
        ), 0) - COALESCE(SUM(ABS(retail_price)) FILTER (
            WHERE supplier_oper_name = 'Возврат'
        ), 0) AS net_revenue,
        COALESCE(SUM(cost_price * quantity) FILTER (
            WHERE supplier_oper_name = 'Продажа'
        ), 0) - COALESCE(SUM(cost_price * quantity) FILTER (
            WHERE supplier_oper_name = 'Возврат'
        ), 0) AS cogs_rub,
        COALESCE(SUM(
            CASE
                WHEN supplier_oper_name = 'Продажа' THEN ABS(ppvz_for_pay)
                WHEN supplier_oper_name = 'Возврат' THEN -ABS(ppvz_for_pay)
                WHEN supplier_oper_name = 'Корректировка эквайринга' THEN ppvz_for_pay
                ELSE 0
            END
        ), 0) AS net_payout,
        COALESCE(SUM(delivery_rub) FILTER (
            WHERE supplier_oper_name IN ('Доставка', 'Логистика')
        ), 0) - COALESCE(SUM(rebill_logistic_cost), 0) AS logistics_rub,
        COALESCE(SUM(storage_fee) FILTER (
            WHERE supplier_oper_name = 'Хранение'
        ), 0) AS storage_rub,
        COALESCE(SUM(penalty_rub) FILTER (
            WHERE supplier_oper_name = 'Штраф'
        ), 0) AS penalty_rub,
        COALESCE(SUM(acceptance_fee), 0) AS acceptance_rub,
        COALESCE(SUM(deduction) FILTER (
            WHERE supplier_oper_name = 'Удержание'
        ), 0)
            + COALESCE(SUM(loyalty_program_fee), 0)
            + COALESCE(SUM(loyalty_points_deducted), 0)
            + COALESCE(SUM(cashbacks_discount), 0) AS other_deductions,
        COALESCE(SUM(additional_payment), 0) AS additional_payments,
        COALESCE(SUM(loyalty_discount_compensation) FILTER (
            WHERE supplier_oper_name = 'Компенсация скидки по программе лояльности'
        ), 0) AS loyalty_compensation,
        COALESCE(SUM(pvz_compensation), 0) AS pvz_compensation
    FROM financial_lines
    GROUP BY sale_date, barcode
),
profit AS (
    SELECT
        components.*,
        net_payout
            + additional_payments
            + loyalty_compensation
            + pvz_compensation
            - logistics_rub
            - storage_rub
            - penalty_rub
            - acceptance_rub
            - other_deductions
            - cogs_rub AS marginal_profit
    FROM components
)
INSERT INTO mart.fct_sales_pnl_daily_sku (
    sale_date, barcode, buyout_qty, return_qty, net_revenue, cogs_rub,
    commission_rub, logistics_rub, storage_rub, penalty_rub, acceptance_rub,
    marginal_profit, margin_percent
)
SELECT
    sale_date,
    barcode,
    buyout_qty,
    return_qty,
    net_revenue,
    cogs_rub,
    net_revenue - net_payout AS commission_rub,
    logistics_rub,
    storage_rub,
    penalty_rub,
    acceptance_rub,
    marginal_profit,
    ROUND(100 * marginal_profit / NULLIF(net_revenue, 0), 2)
FROM profit;
