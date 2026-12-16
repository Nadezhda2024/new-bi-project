DROP TABLE IF EXISTS core.dim_cost_prices CASCADE;

CREATE TABLE core.dim_cost_prices (
    barcode TEXT NOT NULL,
    cost_price NUMERIC,
    valid_from DATE NOT NULL,
    valid_to DATE,
    PRIMARY KEY (barcode, valid_from)
);

WITH unique_prices AS (
    SELECT DISTINCT ON (BTRIM(barcode), valid_from)
        BTRIM(barcode) AS barcode,
        cost_price,
        valid_from
    FROM staging.cost_prices
    WHERE barcode IS NOT NULL
      AND BTRIM(barcode) <> ''
      AND valid_from IS NOT NULL
    ORDER BY BTRIM(barcode), valid_from, _loaded_at DESC NULLS LAST
),
price_periods AS (
    SELECT
        barcode,
        cost_price,
        valid_from,
        LEAD(valid_from) OVER (PARTITION BY barcode ORDER BY valid_from) AS next_valid_from
    FROM unique_prices
)
INSERT INTO core.dim_cost_prices (barcode, cost_price, valid_from, valid_to)
SELECT
    barcode,
    cost_price,
    valid_from,
    COALESCE((next_valid_from - 1), DATE '9999-12-31')
FROM price_periods
ON CONFLICT (barcode, valid_from) DO UPDATE SET
    cost_price = EXCLUDED.cost_price,
    valid_to = EXCLUDED.valid_to;
