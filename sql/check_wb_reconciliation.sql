-- Сверка исходных финансовых отчётов с недельной витриной P&L.
-- Номер отчёта сохраняется в staging.raw_financial_reports, но не переносится в core.
-- sales_revenue рассчитана тем же полем, что и mart.pnl_summary; total_payable не вычитает себестоимость.
WITH report_lines AS (
    SELECT
        report_id,
        report_type,
        date_from,
        date_to,
        supplier_oper_name,
        retail_amount,
        retail_price_with_disc_rub,
        ppvz_for_pay,
        delivery_rub,
        rebill_logistic_cost,
        storage_fee,
        acceptance_fee,
        penalty_rub,
        deduction,
        loyalty_program_fee,
        loyalty_points_deducted,
        cashbacks_discount,
        additional_payment,
        loyalty_discount_compensation,
        pvz_delivery_return_compensation
    FROM staging.raw_financial_reports
    WHERE report_id IN (896764915, 896764957)
      AND date_from = DATE '2026-11-02'
      AND date_to = DATE '2026-11-08'
),
report_metrics AS (
    SELECT
        report_id,
        report_type,
        date_from,
        date_to,
        GROUPING(report_id) = 1 AS is_total,
        COALESCE(SUM(ABS(retail_amount))
            FILTER (WHERE supplier_oper_name = 'Продажа'), 0) AS sales_amount,
        COALESCE(SUM(ABS(retail_price_with_disc_rub))
            FILTER (WHERE supplier_oper_name = 'Продажа'), 0) AS sales_revenue,
        COALESCE(SUM(CASE
            WHEN supplier_oper_name = 'Продажа' THEN ABS(ppvz_for_pay)
            WHEN supplier_oper_name = 'Возврат' THEN -ABS(ppvz_for_pay)
            WHEN supplier_oper_name = 'Корректировка эквайринга' THEN ppvz_for_pay
            ELSE 0
        END), 0) AS goods_payout,
        COALESCE(SUM(delivery_rub)
            FILTER (WHERE supplier_oper_name IN ('Доставка', 'Логистика')), 0)
            - COALESCE(SUM(rebill_logistic_cost), 0) AS logistics_cost,
        COALESCE(SUM(storage_fee)
            FILTER (WHERE supplier_oper_name = 'Хранение'), 0) AS storage_cost,
        COALESCE(SUM(acceptance_fee), 0) AS paid_acceptance,
        COALESCE(SUM(penalty_rub)
            FILTER (WHERE supplier_oper_name = 'Штраф'), 0) AS penalties,
        COALESCE(SUM(CASE
            WHEN supplier_oper_name = 'Удержание' THEN COALESCE(deduction, 0)
            ELSE 0
        END + COALESCE(loyalty_program_fee, 0)
          + COALESCE(loyalty_points_deducted, 0)
          + COALESCE(cashbacks_discount, 0)), 0) AS other_deductions,
        COALESCE(SUM(additional_payment), 0) AS additional_payments,
        COALESCE(SUM(loyalty_discount_compensation)
            FILTER (
                WHERE supplier_oper_name = 'Компенсация скидки по программе лояльности'
            ), 0) AS loyalty_compensation,
        COALESCE(SUM(pvz_delivery_return_compensation), 0) AS pvz_compensation
    FROM report_lines
    GROUP BY GROUPING SETS (
        (report_id, report_type, date_from, date_to),
        ()
    )
),
report_totals AS (
    SELECT
        report_metrics.*,
        goods_payout + additional_payments + loyalty_compensation + pvz_compensation
            - logistics_cost - storage_cost - paid_acceptance - penalties
            - other_deductions AS total_payable
    FROM report_metrics
),
mart_week AS (
    SELECT
        sales_revenue,
        net_payout AS goods_payout,
        logistics_cost,
        storage_cost,
        acceptance_cost AS paid_acceptance,
        penalties,
        other_deductions,
        additional_payments,
        loyalty_compensation,
        pvz_compensation,
        net_payout + additional_payments + loyalty_compensation + pvz_compensation
            - logistics_cost - storage_cost - acceptance_cost - penalties
            - other_deductions AS total_payable
    FROM mart.pnl_summary
    WHERE week_start = DATE '2026-11-02'
      AND is_total IS FALSE
)
SELECT
    CASE WHEN report_totals.is_total THEN 'ИТОГО ПО ОТЧЁТАМ' ELSE 'ОТЧЁТ' END AS row_type,
    report_totals.report_id,
    report_totals.report_type,
    report_totals.date_from,
    report_totals.date_to,
    report_totals.sales_amount,
    report_totals.sales_revenue,
    report_totals.goods_payout,
    report_totals.logistics_cost,
    report_totals.storage_cost,
    report_totals.paid_acceptance,
    report_totals.penalties,
    report_totals.other_deductions,
    report_totals.additional_payments,
    report_totals.loyalty_compensation,
    report_totals.pvz_compensation,
    report_totals.total_payable,
    mart_week.sales_revenue AS mart_sales_revenue,
    mart_week.goods_payout AS mart_goods_payout,
    mart_week.logistics_cost AS mart_logistics_cost,
    mart_week.storage_cost AS mart_storage_cost,
    mart_week.paid_acceptance AS mart_paid_acceptance,
    mart_week.penalties AS mart_penalties,
    mart_week.other_deductions AS mart_other_deductions,
    mart_week.additional_payments AS mart_additional_payments,
    mart_week.loyalty_compensation AS mart_loyalty_compensation,
    mart_week.pvz_compensation AS mart_pvz_compensation,
    mart_week.total_payable AS mart_total_payable,
    CASE WHEN report_totals.is_total
        THEN report_totals.sales_revenue - mart_week.sales_revenue
    END AS diff_sales_revenue,
    CASE WHEN report_totals.is_total
        THEN report_totals.goods_payout - mart_week.goods_payout
    END AS diff_goods_payout,
    CASE WHEN report_totals.is_total
        THEN report_totals.logistics_cost - mart_week.logistics_cost
    END AS diff_logistics_cost,
    CASE WHEN report_totals.is_total
        THEN report_totals.storage_cost - mart_week.storage_cost
    END AS diff_storage_cost,
    CASE WHEN report_totals.is_total
        THEN report_totals.paid_acceptance - mart_week.paid_acceptance
    END AS diff_paid_acceptance,
    CASE WHEN report_totals.is_total
        THEN report_totals.penalties - mart_week.penalties
    END AS diff_penalties,
    CASE WHEN report_totals.is_total
        THEN report_totals.other_deductions - mart_week.other_deductions
    END AS diff_other_deductions,
    CASE WHEN report_totals.is_total
        THEN report_totals.additional_payments - mart_week.additional_payments
    END AS diff_additional_payments,
    CASE WHEN report_totals.is_total
        THEN report_totals.loyalty_compensation - mart_week.loyalty_compensation
    END AS diff_loyalty_compensation,
    CASE WHEN report_totals.is_total
        THEN report_totals.pvz_compensation - mart_week.pvz_compensation
    END AS diff_pvz_compensation,
    CASE WHEN report_totals.is_total
        THEN report_totals.total_payable - mart_week.total_payable
    END AS diff_total_payable
FROM report_totals
LEFT JOIN mart_week ON TRUE
ORDER BY report_totals.is_total, report_totals.report_id;
