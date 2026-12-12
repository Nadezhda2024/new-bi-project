CREATE TABLE IF NOT EXISTS mart.fct_sales_pnl_daily_sku (
    operation_date DATE NOT NULL,
    barcode TEXT NOT NULL,
    sales_qty INTEGER NOT NULL,
    returns_qty INTEGER NOT NULL,
    sales_revenue NUMERIC(16, 2) NOT NULL,
    returns_amount NUMERIC(16, 2) NOT NULL,
    net_revenue NUMERIC(16, 2) NOT NULL,
    wb_commission NUMERIC(16, 2) NOT NULL,
    logistics_cost NUMERIC(16, 2) NOT NULL,
    storage_cost NUMERIC(16, 2) NOT NULL,
    penalties NUMERIC(16, 2) NOT NULL,
    other_deductions NUMERIC(16, 2) NOT NULL,
    loyalty_compensation NUMERIC(16, 2) NOT NULL,
    pvz_compensation NUMERIC(16, 2) NOT NULL,
    cost_of_net_buyouts NUMERIC(16, 2) NOT NULL,
    marginal_profit NUMERIC(16, 2) NOT NULL,
    PRIMARY KEY (operation_date, barcode)
);

TRUNCATE TABLE mart.fct_sales_pnl_daily_sku;

WITH financial_lines AS (
    SELECT
        COALESCE(sale_dt, rr_dt, order_dt)::DATE AS operation_date,
        COALESCE(NULLIF(BTRIM(barcode), ''), 'NO_SKU') AS barcode,
        supplier_oper_name,
        ABS(COALESCE(quantity, 0)) AS quantity,
        COALESCE(retail_price_with_disc_rub, 0) AS retail_price_with_disc_rub,
        COALESCE(ppvz_for_pay, 0) AS ppvz_for_pay,
        COALESCE(delivery_rub, 0) AS delivery_rub,
        COALESCE(rebill_logistic_cost, 0) AS rebill_logistic_cost,
        COALESCE(storage_fee, 0) AS storage_fee,
        COALESCE(acceptance, 0) AS acceptance,
        COALESCE(penalty, 0) AS penalty,
        COALESCE(deduction, 0) AS deduction,
        COALESCE(loyalty_program_fee, 0) AS loyalty_program_fee,
        COALESCE(loyalty_points_deducted, 0) AS loyalty_points_deducted,
        COALESCE(cashbacks_discount, 0) AS cashbacks_discount,
        COALESCE(additional_payment, 0) AS additional_payment,
        COALESCE(loyalty_discount_compensation, 0) AS loyalty_discount_compensation,
        COALESCE(pvz_delivery_return_compensation, 0) AS pvz_delivery_return_compensation,
        COALESCE(cost_price, 0) AS cost_price
    FROM core.fct_financial_reports
),
daily_components AS (
    SELECT
        operation_date,
        barcode,
        COALESCE(SUM(quantity) FILTER (WHERE supplier_oper_name = 'Продажа'), 0)
            AS sales_qty,
        COALESCE(SUM(quantity) FILTER (WHERE supplier_oper_name = 'Возврат'), 0)
            AS returns_qty,
        COALESCE(SUM(ABS(retail_price_with_disc_rub))
            FILTER (WHERE supplier_oper_name = 'Продажа'), 0)
            AS sales_revenue,
        COALESCE(SUM(ABS(retail_price_with_disc_rub))
            FILTER (WHERE supplier_oper_name = 'Возврат'), 0)
            AS returns_amount,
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
        COALESCE(SUM(storage_fee)
            FILTER (WHERE supplier_oper_name = 'Хранение'), 0) AS storage_cost,
        COALESCE(SUM(acceptance), 0) AS acceptance_cost,
        COALESCE(SUM(penalty)
            FILTER (WHERE supplier_oper_name = 'Штраф'), 0) AS penalties,
        COALESCE(SUM(deduction)
            FILTER (WHERE supplier_oper_name = 'Удержание'), 0)
            + COALESCE(SUM(loyalty_program_fee), 0)
            + COALESCE(SUM(loyalty_points_deducted), 0)
            + COALESCE(SUM(cashbacks_discount), 0) AS other_deductions,
        COALESCE(SUM(additional_payment), 0) AS additional_payments,
        COALESCE(SUM(loyalty_discount_compensation)
            FILTER (WHERE supplier_oper_name = 'Компенсация скидки по программе лояльности'), 0)
            AS loyalty_compensation,
        COALESCE(SUM(pvz_delivery_return_compensation), 0) AS pvz_compensation,
        COALESCE(SUM(cost_price * quantity)
            FILTER (WHERE supplier_oper_name = 'Продажа'), 0)
            - COALESCE(SUM(cost_price * quantity)
                FILTER (WHERE supplier_oper_name = 'Возврат'), 0)
            AS cost_of_net_buyouts
    FROM financial_lines
    GROUP BY operation_date, barcode
),
calculated AS (
    SELECT
        operation_date,
        barcode,
        sales_qty,
        returns_qty,
        sales_revenue,
        returns_amount,
        sales_revenue - returns_amount AS net_revenue,
        (sales_revenue - returns_amount) - net_payout AS wb_commission,
        logistics_cost,
        storage_cost,
        penalties,
        other_deductions,
        loyalty_compensation,
        pvz_compensation,
        cost_of_net_buyouts,
        net_payout
            + additional_payments
            + loyalty_compensation
            + pvz_compensation
            - logistics_cost
            - storage_cost
            - acceptance_cost
            - penalties
            - other_deductions
            - cost_of_net_buyouts AS marginal_profit
    FROM daily_components
)
INSERT INTO mart.fct_sales_pnl_daily_sku (
    operation_date,
    barcode,
    sales_qty,
    returns_qty,
    sales_revenue,
    returns_amount,
    net_revenue,
    wb_commission,
    logistics_cost,
    storage_cost,
    penalties,
    other_deductions,
    loyalty_compensation,
    pvz_compensation,
    cost_of_net_buyouts,
    marginal_profit
)
SELECT
    operation_date,
    barcode,
    sales_qty,
    returns_qty,
    sales_revenue,
    returns_amount,
    net_revenue,
    wb_commission,
    logistics_cost,
    storage_cost,
    penalties,
    other_deductions,
    loyalty_compensation,
    pvz_compensation,
    cost_of_net_buyouts,
    marginal_profit
FROM calculated;

COMMENT ON TABLE mart.fct_sales_pnl_daily_sku IS
    'Ежедневный P&L по дате операции и barcode; общие строки финансового отчёта имеют barcode NO_SKU.';
COMMENT ON COLUMN mart.fct_sales_pnl_daily_sku.operation_date IS
    'Дата операции: sale_dt, затем rr_dt, затем order_dt.';
COMMENT ON COLUMN mart.fct_sales_pnl_daily_sku.barcode IS
    'Штрихкод товара или технический ключ NO_SKU для общих расходов.';

ALTER TABLE mart.fct_sales_pnl_daily_sku OWNER TO wb_user;
