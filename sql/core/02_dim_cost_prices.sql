-- Создаём таблицу истории закупочных цен.
CREATE TABLE IF NOT EXISTS core.dim_cost_prices (
    barcode TEXT NOT NULL,
    cost_price NUMERIC(14, 2) NOT NULL,
    valid_from DATE NOT NULL,
    valid_to DATE NOT NULL,
    PRIMARY KEY (barcode, valid_from)
);

ALTER TABLE core.dim_cost_prices
ALTER COLUMN cost_price TYPE NUMERIC(14, 2)
USING cost_price::NUMERIC(14, 2);

-- Очищаем таблицу перед полной загрузкой.
TRUNCATE TABLE core.dim_cost_prices;

-- Убираем дубликаты цен на одну дату и определяем периоды их действия.
WITH unique_prices AS (
    SELECT
        DISTINCT ON (TRIM(barcode), valid_from)
        TRIM(barcode) AS barcode,
        cost_price,
        valid_from
    FROM staging.cost_prices
    WHERE barcode IS NOT NULL
      AND TRIM(barcode) <> ''
      AND cost_price IS NOT NULL
      AND valid_from IS NOT NULL
    ORDER BY TRIM(barcode), valid_from, _loaded_at DESC
),
price_periods AS (
    SELECT
        barcode,
        cost_price,
        valid_from,
        LEAD(valid_from) OVER (
            PARTITION BY TRIM(barcode)
            ORDER BY valid_from
        ) AS next_valid_from
    FROM unique_prices
)
INSERT INTO core.dim_cost_prices (
    barcode,
    cost_price,
    valid_from,
    valid_to
)
SELECT
    barcode,
    cost_price,
    valid_from,
    COALESCE(
        (next_valid_from - INTERVAL '1 day')::DATE,
        '2099-12-31'::DATE
    ) AS valid_to
FROM price_periods;

-- Выдаём пользователю права на таблицу.
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE core.dim_cost_prices TO wb_user;
