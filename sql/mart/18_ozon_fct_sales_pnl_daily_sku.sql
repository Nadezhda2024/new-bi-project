DROP TABLE IF EXISTS mart.ozon_fct_sales_pnl_daily_sku CASCADE;

CREATE TABLE mart.ozon_fct_sales_pnl_daily_sku (
    accrual_date DATE NOT NULL REFERENCES mart.dim_date (date_id),
    sku BIGINT NOT NULL REFERENCES mart.ozon_dim_cards (sku),
    sold_qty BIGINT NOT NULL,
    return_qty BIGINT NOT NULL,
    gross_sales_rub NUMERIC(16, 2) NOT NULL,
    coinvestment_rub NUMERIC(16, 2) NOT NULL,
    commission_rub NUMERIC(16, 2) NOT NULL,
    logistics_rub NUMERIC(16, 2) NOT NULL,
    other_fees_rub NUMERIC(16, 2) NOT NULL,
    net_payout_rub NUMERIC(16, 2) NOT NULL,
    cogs_rub NUMERIC(16, 2) NOT NULL,
    marginal_profit NUMERIC(16, 2) NOT NULL,
    margin_percent NUMERIC(8, 2),
    PRIMARY KEY (accrual_date, sku)
);

WITH financial AS (
    SELECT
        reports.*,
        COALESCE(reports.sku, 0) AS card_sku,
        cards.barcode
    FROM core.ozon_fct_financial_reports AS reports
    LEFT JOIN core.ozon_dim_cards AS cards
        ON cards.sku = reports.sku
),
costed AS (
    SELECT
        financial.*,
        COALESCE(prices.cost_price, 0) AS cost_price
    FROM financial
    LEFT JOIN core.dim_cost_prices AS prices
        ON prices.barcode = financial.barcode
       AND financial.accrual_date BETWEEN prices.valid_from
           AND COALESCE(prices.valid_to, DATE 'infinity')
),
components AS (
    SELECT
        accrual_date,
        card_sku AS sku,
        COALESCE(SUM(quantity) FILTER (
            WHERE accrued_category = 'POSTING'
              AND COALESCE(total_amount, 0) > 0
        ), 0) AS sold_qty,
        COALESCE(SUM(ABS(quantity)) FILTER (
            WHERE accrued_category = 'POSTING'
              AND COALESCE(total_amount, 0) < 0
        ), 0) AS return_qty,
        COALESCE(SUM(
            COALESCE(seller_price, sale_price, 0)
            * quantity
            * CASE WHEN COALESCE(total_amount, 0) < 0 THEN -1 ELSE 1 END
        ) FILTER (
            WHERE accrued_category = 'POSTING'
        ), 0) AS gross_sales_rub,
        COALESCE(SUM(
            COALESCE(coinvestment, 0) * quantity
        ) FILTER (
            WHERE accrued_category = 'POSTING'
        ), 0) AS coinvestment_rub,
        -COALESCE(SUM(
            COALESCE(commission_amount, 0) * quantity
        ) FILTER (
            WHERE accrued_category = 'POSTING'
        ), 0) AS commission_rub,
        -(
            COALESCE(SUM(delivery_amount) FILTER (
                WHERE accrued_category = 'POSTING'
            ), 0)
            + COALESCE(SUM(accrued_amount) FILTER (
                WHERE accrued_category = 'ITEM'
            ), 0)
        ) AS logistics_rub,
        -COALESCE(SUM(accrued_amount) FILTER (
            WHERE accrued_category IN ('ITEM', 'NON_ITEM', 'CONTAINER')
              AND type_id NOT IN (41, 74, 54, 33, 3, 4, 130, 19, 23, 87)
        ), 0) AS other_fees_rub,
        COALESCE(SUM(
            COALESCE(accrued_amount, total_amount, 0)
        ) FILTER (
            WHERE type_id IS DISTINCT FROM 41
        ), 0) AS net_payout_rub,
        COALESCE(SUM(cost_price * quantity) FILTER (
            WHERE accrued_category = 'POSTING'
              AND COALESCE(total_amount, 0) > 0
        ), 0)
        - COALESCE(SUM(cost_price * ABS(quantity)) FILTER (
            WHERE accrued_category = 'POSTING'
              AND COALESCE(total_amount, 0) < 0
        ), 0) AS cogs_rub
    FROM costed
    GROUP BY accrual_date, card_sku
),
profit AS (
    SELECT
        components.*,
        net_payout_rub - cogs_rub AS marginal_profit
    FROM components
)
INSERT INTO mart.ozon_fct_sales_pnl_daily_sku (
    accrual_date, sku, sold_qty, return_qty, gross_sales_rub,
    coinvestment_rub, commission_rub, logistics_rub, other_fees_rub,
    net_payout_rub, cogs_rub, marginal_profit, margin_percent
)
SELECT
    accrual_date,
    sku,
    sold_qty,
    return_qty,
    gross_sales_rub,
    coinvestment_rub,
    commission_rub,
    logistics_rub,
    other_fees_rub,
    net_payout_rub,
    cogs_rub,
    marginal_profit,
    ROUND(
        100.0 * marginal_profit / NULLIF(gross_sales_rub, 0),
        2
    )
FROM profit;
