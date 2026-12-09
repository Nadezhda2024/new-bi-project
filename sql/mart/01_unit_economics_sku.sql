-- Создаём витрину юнит-экономики по штрихкодам.
CREATE TABLE IF NOT EXISTS mart.unit_economics_sku (
    barcode TEXT PRIMARY KEY,
    nm_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    brand TEXT,
    title TEXT,
    order_count BIGINT NOT NULL,
    order_amount NUMERIC(16, 2) NOT NULL,
    sales_amount NUMERIC(16, 2) NOT NULL,
    returns_amount NUMERIC(16, 2) NOT NULL,
    net_revenue NUMERIC(16, 2) NOT NULL,
    sales_count BIGINT NOT NULL,
    returns_count BIGINT NOT NULL,
    net_buyout_count BIGINT NOT NULL,
    refusals_count BIGINT NOT NULL,
    buyout_percent NUMERIC(8, 2),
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
    profit_per_unit NUMERIC(16, 2),
    abc_group CHAR(1) NOT NULL
);

-- Пересобираем витрину полностью.
TRUNCATE TABLE mart.unit_economics_sku;

-- Подготавливаем финансовые строки и агрегируем показатели по товарам.
WITH financial_lines AS (
    SELECT
        NULLIF(TRIM(barcode), '') AS barcode,
        supplier_oper_name,
        COALESCE(retail_price_with_disc_rub, 0) AS retail_price,
        COALESCE(ppvz_for_pay, 0) AS payout,
        COALESCE(delivery_rub, 0) AS delivery,
        COALESCE(rebill_logistic_cost, 0) AS logistics_rebill,
        COALESCE(storage_fee, 0) AS storage,
        COALESCE(acceptance, 0) AS acceptance,
        COALESCE(penalty, 0) AS penalty,
        COALESCE(deduction, 0) AS deduction,
        COALESCE(acquiring_fee, 0) + COALESCE(loyalty_program_fee, 0)
            + COALESCE(loyalty_points_deducted, 0) + COALESCE(cashbacks_discount, 0)
            AS payment_deductions,
        COALESCE(additional_payment, 0) AS additional_payment,
        COALESCE(loyalty_discount_compensation, 0) AS loyalty_compensation,
        COALESCE(pvz_delivery_return_compensation, 0) AS pvz_compensation,
        COALESCE(cost_price, 0) AS cost_price,
        COALESCE(quantity, 0) AS quantity,
        COALESCE(return_amount, 0) AS return_amount
    FROM core.fct_financial_reports
),
orders_cte AS (
    SELECT
        barcode,
        COUNT(*) AS order_count,
        COALESCE(SUM(total_price), 0) AS order_amount
    FROM core.fct_orders
    WHERE barcode IS NOT NULL
      AND TRIM(barcode) <> ''
    GROUP BY barcode
),
sales_fin_cte AS (
    SELECT
        barcode,
        COALESCE(SUM(ABS(retail_price)) FILTER (WHERE supplier_oper_name = 'Продажа'), 0)
            AS sales_amount,
        COALESCE(SUM(ABS(retail_price)) FILTER (WHERE supplier_oper_name = 'Возврат'), 0)
            AS returns_amount,
        COUNT(*) FILTER (WHERE supplier_oper_name = 'Продажа') AS sales_count,
        COUNT(*) FILTER (WHERE supplier_oper_name = 'Возврат') AS returns_count,
        COUNT(*) FILTER (WHERE return_amount = 1 AND delivery > 0) AS refusals_count,
        COALESCE(SUM(CASE
            WHEN supplier_oper_name = 'Продажа' THEN ABS(payout)
            WHEN supplier_oper_name = 'Возврат' THEN -ABS(payout)
            WHEN supplier_oper_name = 'Корректировка эквайринга' THEN payout
            ELSE 0
        END), 0) AS net_payout,
        COALESCE(SUM(delivery) FILTER (
            WHERE supplier_oper_name IN ('Доставка', 'Логистика')
        ), 0) - COALESCE(SUM(logistics_rebill), 0) AS logistics_cost,
        COALESCE(SUM(storage) FILTER (WHERE supplier_oper_name = 'Хранение'), 0)
            AS storage_cost,
        COALESCE(SUM(acceptance), 0) AS acceptance_cost,
        COALESCE(SUM(penalty) FILTER (WHERE supplier_oper_name = 'Штраф'), 0) AS penalties,
        COALESCE(SUM(deduction) FILTER (WHERE supplier_oper_name = 'Удержание'), 0)
            + COALESCE(SUM(payment_deductions), 0) AS other_deductions,
        COALESCE(SUM(additional_payment), 0) AS additional_payments,
        COALESCE(SUM(loyalty_compensation) FILTER (
            WHERE supplier_oper_name = 'Компенсация скидки по программе лояльности'
        ), 0) AS loyalty_compensation,
        COALESCE(SUM(pvz_compensation), 0) AS pvz_compensation,
        COALESCE(SUM(cost_price * ABS(quantity)) FILTER (
            WHERE supplier_oper_name = 'Продажа'
        ), 0) - COALESCE(SUM(cost_price * ABS(quantity)) FILTER (
            WHERE supplier_oper_name = 'Возврат'
        ), 0) AS cost_of_net_buyouts
    FROM financial_lines
    WHERE barcode IS NOT NULL
    GROUP BY barcode
),
shared_costs_cte AS (
    SELECT
        COALESCE(SUM(delivery) FILTER (
            WHERE supplier_oper_name IN ('Доставка', 'Логистика')
        ), 0) - COALESCE(SUM(logistics_rebill), 0) AS logistics_cost,
        COALESCE(SUM(storage) FILTER (WHERE supplier_oper_name = 'Хранение'), 0)
            AS storage_cost,
        COALESCE(SUM(acceptance), 0) AS acceptance_cost,
        COALESCE(SUM(penalty) FILTER (WHERE supplier_oper_name = 'Штраф'), 0) AS penalties,
        COALESCE(SUM(deduction) FILTER (WHERE supplier_oper_name = 'Удержание'), 0)
            + COALESCE(SUM(payment_deductions), 0) AS other_deductions
    FROM financial_lines
    WHERE barcode IS NULL
),
product_metrics AS (
    SELECT
        product.barcode,
        product.nm_id,
        product.supplier_article,
        product.subject_name,
        product.brand,
        product.title,
        COALESCE(orders.order_count, 0) AS order_count,
        COALESCE(orders.order_amount, 0) AS order_amount,
        COALESCE(finance.sales_amount, 0) AS sales_amount,
        COALESCE(finance.returns_amount, 0) AS returns_amount,
        COALESCE(finance.sales_amount, 0) - COALESCE(finance.returns_amount, 0)
            AS net_revenue,
        COALESCE(finance.sales_count, 0) AS sales_count,
        COALESCE(finance.returns_count, 0) AS returns_count,
        COALESCE(finance.sales_count, 0) - COALESCE(finance.returns_count, 0)
            AS net_buyout_count,
        COALESCE(finance.refusals_count, 0) AS refusals_count,
        COALESCE(finance.net_payout, 0) AS net_payout,
        COALESCE(finance.logistics_cost, 0) AS product_logistics_cost,
        COALESCE(finance.storage_cost, 0) AS product_storage_cost,
        COALESCE(finance.acceptance_cost, 0) AS product_acceptance_cost,
        COALESCE(finance.penalties, 0) AS product_penalties,
        COALESCE(finance.other_deductions, 0) AS product_other_deductions,
        COALESCE(finance.additional_payments, 0) AS additional_payments,
        COALESCE(finance.loyalty_compensation, 0) AS loyalty_compensation,
        COALESCE(finance.pvz_compensation, 0) AS pvz_compensation,
        COALESCE(finance.cost_of_net_buyouts, 0) AS cost_of_net_buyouts
    FROM core.dim_products AS product
    LEFT JOIN orders_cte AS orders ON orders.barcode = product.barcode
    LEFT JOIN sales_fin_cte AS finance ON finance.barcode = product.barcode
),
weighted_products AS (
    SELECT
        product_metrics.*,
        SUM(net_revenue) OVER () AS total_net_revenue
    FROM product_metrics
),
allocated_costs AS (
    SELECT
        products.*,
        products.product_logistics_cost
            + costs.logistics_cost * COALESCE(
                products.net_revenue / NULLIF(products.total_net_revenue, 0), 0
            ) AS logistics_cost,
        products.product_storage_cost
            + costs.storage_cost * COALESCE(
                products.net_revenue / NULLIF(products.total_net_revenue, 0), 0
            ) AS storage_cost,
        products.product_acceptance_cost
            + costs.acceptance_cost * COALESCE(
                products.net_revenue / NULLIF(products.total_net_revenue, 0), 0
            ) AS acceptance_cost,
        products.product_penalties
            + costs.penalties * COALESCE(
                products.net_revenue / NULLIF(products.total_net_revenue, 0), 0
            ) AS penalties,
        products.product_other_deductions
            + costs.other_deductions * COALESCE(
                products.net_revenue / NULLIF(products.total_net_revenue, 0), 0
            ) AS other_deductions
    FROM weighted_products AS products
    CROSS JOIN shared_costs_cte AS costs
),
profits AS (
    SELECT
        allocated_costs.*,
        net_revenue - net_payout AS wb_commission,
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
    FROM allocated_costs
),
ranked_products AS (
    SELECT
        profits.*,
        SUM(marginal_profit) OVER (ORDER BY marginal_profit DESC) AS cumulative_profit,
        SUM(marginal_profit) OVER () AS total_profit
    FROM profits
)
INSERT INTO mart.unit_economics_sku (
    barcode,
    nm_id,
    supplier_article,
    subject_name,
    brand,
    title,
    order_count,
    order_amount,
    sales_amount,
    returns_amount,
    net_revenue,
    sales_count,
    returns_count,
    net_buyout_count,
    refusals_count,
    buyout_percent,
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
    profit_per_unit,
    abc_group
)
SELECT
    barcode,
    nm_id,
    supplier_article,
    subject_name,
    brand,
    title,
    order_count,
    order_amount,
    sales_amount,
    returns_amount,
    net_revenue,
    sales_count,
    returns_count,
    net_buyout_count,
    refusals_count,
    ROUND(100.0 * net_buyout_count / NULLIF(order_count, 0), 2) AS buyout_percent,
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
    ROUND(marginal_profit / NULLIF(net_buyout_count, 0), 2) AS profit_per_unit,
    CASE
        WHEN cumulative_profit / NULLIF(total_profit, 0) <= 0.80 THEN 'A'
        WHEN cumulative_profit / NULLIF(total_profit, 0) <= 0.95 THEN 'B'
        ELSE 'C'
    END AS abc_group
FROM ranked_products;

-- Описываем назначение витрины и её полей.
COMMENT ON TABLE mart.unit_economics_sku IS 'Юнит-экономика товаров по штрихкодам.';
COMMENT ON COLUMN mart.unit_economics_sku.barcode IS 'Штрихкод товара.';
COMMENT ON COLUMN mart.unit_economics_sku.nm_id IS 'Артикул товара Wildberries.';
COMMENT ON COLUMN mart.unit_economics_sku.supplier_article IS 'Артикул продавца.';
COMMENT ON COLUMN mart.unit_economics_sku.subject_name IS 'Название предмета товара.';
COMMENT ON COLUMN mart.unit_economics_sku.brand IS 'Бренд товара.';
COMMENT ON COLUMN mart.unit_economics_sku.title IS 'Наименование товара.';
COMMENT ON COLUMN mart.unit_economics_sku.order_count IS 'Количество заказов.';
COMMENT ON COLUMN mart.unit_economics_sku.order_amount IS 'Сумма заказов до скидок.';
COMMENT ON COLUMN mart.unit_economics_sku.sales_amount IS 'Сумма продаж по финансовым отчётам.';
COMMENT ON COLUMN mart.unit_economics_sku.returns_amount IS 'Сумма возвратов по финансовым отчётам.';
COMMENT ON COLUMN mart.unit_economics_sku.net_revenue IS 'Выручка за вычетом возвратов.';
COMMENT ON COLUMN mart.unit_economics_sku.sales_count IS 'Количество операций продажи.';
COMMENT ON COLUMN mart.unit_economics_sku.returns_count IS 'Количество операций возврата.';
COMMENT ON COLUMN mart.unit_economics_sku.net_buyout_count IS 'Продажи за вычетом возвратов.';
COMMENT ON COLUMN mart.unit_economics_sku.refusals_count IS 'Количество отказов при доставке.';
COMMENT ON COLUMN mart.unit_economics_sku.buyout_percent IS 'Доля чистых выкупов от заказов, в процентах.';
COMMENT ON COLUMN mart.unit_economics_sku.net_payout IS 'Чистая сумма к перечислению продавцу.';
COMMENT ON COLUMN mart.unit_economics_sku.wb_commission IS 'Разница между чистой выручкой и перечислением.';
COMMENT ON COLUMN mart.unit_economics_sku.logistics_cost IS 'Расходы на логистику за вычетом сторно.';
COMMENT ON COLUMN mart.unit_economics_sku.storage_cost IS 'Расходы на хранение.';
COMMENT ON COLUMN mart.unit_economics_sku.acceptance_cost IS 'Расходы на приёмку.';
COMMENT ON COLUMN mart.unit_economics_sku.penalties IS 'Штрафы.';
COMMENT ON COLUMN mart.unit_economics_sku.other_deductions IS 'Прочие удержания и комиссии.';
COMMENT ON COLUMN mart.unit_economics_sku.additional_payments IS 'Дополнительные выплаты.';
COMMENT ON COLUMN mart.unit_economics_sku.loyalty_compensation IS 'Компенсация скидки по программе лояльности.';
COMMENT ON COLUMN mart.unit_economics_sku.pvz_compensation IS 'Возмещение за выдачу и возврат на ПВЗ.';
COMMENT ON COLUMN mart.unit_economics_sku.cost_of_net_buyouts IS 'Себестоимость продаж за вычетом возвратов.';
COMMENT ON COLUMN mart.unit_economics_sku.marginal_profit IS 'Маржинальная прибыль после расходов и себестоимости.';
COMMENT ON COLUMN mart.unit_economics_sku.margin_percent IS 'Маржинальная прибыль как доля чистой выручки.';
COMMENT ON COLUMN mart.unit_economics_sku.profit_per_unit IS 'Маржинальная прибыль на один чистый выкуп.';
COMMENT ON COLUMN mart.unit_economics_sku.abc_group IS 'Группа ABC по накопительной положительной прибыли.';

-- Передаём владение таблицей пользователю витрин.
ALTER TABLE mart.unit_economics_sku OWNER TO wb_user;
