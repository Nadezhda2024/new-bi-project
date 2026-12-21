DROP TABLE IF EXISTS core.ozon_fct_financial_reports CASCADE;

CREATE TABLE core.ozon_fct_financial_reports (
    accrual_id BIGINT NOT NULL,
    fee_key TEXT NOT NULL,
    fee_kind TEXT,
    accrual_date DATE NOT NULL,
    accrued_category TEXT,
    posting_number TEXT,
    type_id INTEGER,
    type_name TEXT,
    sku BIGINT,
    quantity INTEGER,
    accrued_amount NUMERIC(16, 2),
    total_amount NUMERIC(16, 2),
    currency TEXT,
    sale_price NUMERIC(16, 2),
    seller_price NUMERIC(16, 2),
    coinvestment NUMERIC(16, 2),
    commission_amount NUMERIC(16, 2),
    delivery_amount NUMERIC(16, 2),
    PRIMARY KEY (accrual_id, fee_key)
);

WITH posting_rows AS (
    SELECT
        accrual.accrual_id,
        'posting:' || (product.idx - 1)::TEXT AS fee_key,
        accrual.fee_kind,
        accrual.accrual_date,
        accrual.accrued_category,
        COALESCE(
            NULLIF(accrual.posting_number, ''),
            NULLIF(accrual.unit_number, '')
        ) AS posting_number,
        accrual.type_id,
        NULLIF(product.elem ->> 'sku', '')::BIGINT AS sku,
        COALESCE(
            NULLIF(product.elem ->> 'quantity', '')::INTEGER,
            0
        ) AS quantity,
        NULL::NUMERIC AS accrued_amount,
        accrual.total_amount,
        COALESCE(
            accrual.accrued_currency,
            accrual.total_currency,
            'RUB'
        ) AS currency,
        NULLIF(
            product.elem #>> '{commission,sale_price,amount}',
            ''
        )::NUMERIC(16, 2) AS sale_price,
        NULLIF(
            product.elem #>> '{commission,seller_price,amount}',
            ''
        )::NUMERIC(16, 2) AS seller_price,
        NULLIF(
            product.elem #>> '{commission,coinvestment,amount}',
            ''
        )::NUMERIC(16, 2) AS coinvestment,
        NULLIF(
            product.elem #>> '{commission,commission,amount}',
            ''
        )::NUMERIC(16, 2) AS commission_amount,
        NULLIF(
            product.elem #>> '{delivery,total_accrued,amount}',
            ''
        )::NUMERIC(16, 2) AS delivery_amount
    FROM staging.ozon_accrual_by_day AS accrual
    CROSS JOIN LATERAL jsonb_array_elements(
        accrual.raw_payload -> 'posting' -> 'products'
    ) WITH ORDINALITY AS product(elem, idx)
    WHERE accrual.accrued_category = 'POSTING'
      AND jsonb_typeof(
          accrual.raw_payload -> 'posting' -> 'products'
      ) = 'array'
      AND accrual.accrual_id IS NOT NULL
      AND accrual.accrual_date IS NOT NULL
),
regular_rows AS (
    SELECT
        accrual.accrual_id,
        accrual.fee_key,
        accrual.fee_kind,
        accrual.accrual_date,
        accrual.accrued_category,
        COALESCE(
            NULLIF(accrual.posting_number, ''),
            NULLIF(accrual.unit_number, '')
        ) AS posting_number,
        accrual.type_id,
        accrual.sku,
        accrual.quantity,
        accrual.accrued_amount,
        accrual.total_amount,
        COALESCE(
            accrual.accrued_currency,
            accrual.total_currency,
            'RUB'
        ) AS currency,
        NULL::NUMERIC(16, 2) AS sale_price,
        NULL::NUMERIC(16, 2) AS seller_price,
        NULL::NUMERIC(16, 2) AS coinvestment,
        NULL::NUMERIC(16, 2) AS commission_amount,
        NULL::NUMERIC(16, 2) AS delivery_amount
    FROM staging.ozon_accrual_by_day AS accrual
    WHERE NOT (
        accrual.accrued_category = 'POSTING'
        AND jsonb_typeof(
            accrual.raw_payload -> 'posting' -> 'products'
        ) = 'array'
    )
      AND accrual.accrual_id IS NOT NULL
      AND accrual.accrual_date IS NOT NULL
      AND accrual.fee_key IS NOT NULL
),
financial_rows AS (
    SELECT * FROM posting_rows
    UNION ALL
    SELECT * FROM regular_rows
)
INSERT INTO core.ozon_fct_financial_reports (
    accrual_id, fee_key, fee_kind, accrual_date, accrued_category,
    posting_number, type_id, type_name, sku, quantity, accrued_amount,
    total_amount, currency, sale_price, seller_price, coinvestment,
    commission_amount, delivery_amount
)
SELECT
    financial_rows.accrual_id,
    financial_rows.fee_key,
    financial_rows.fee_kind,
    financial_rows.accrual_date,
    financial_rows.accrued_category,
    financial_rows.posting_number,
    financial_rows.type_id,
    accrual_types.name,
    financial_rows.sku,
    financial_rows.quantity,
    financial_rows.accrued_amount,
    financial_rows.total_amount,
    financial_rows.currency,
    financial_rows.sale_price,
    financial_rows.seller_price,
    financial_rows.coinvestment,
    financial_rows.commission_amount,
    financial_rows.delivery_amount
FROM financial_rows
LEFT JOIN staging.ozon_accrual_types AS accrual_types
    USING (type_id);
