DROP TABLE IF EXISTS mart.dim_sku CASCADE;

CREATE TABLE mart.dim_sku (
    barcode TEXT PRIMARY KEY,
    nm_id BIGINT NOT NULL REFERENCES mart.dim_cards (nm_id),
    chrt_id BIGINT NOT NULL,
    tech_size TEXT NOT NULL,
    current_cost_price NUMERIC
);

TRUNCATE TABLE mart.dim_sku CASCADE;

INSERT INTO mart.dim_sku (barcode, nm_id, chrt_id, tech_size, current_cost_price)
SELECT
    sku.barcode,
    COALESCE(cards.nm_id, 0),
    COALESCE(sku.chrt_id, 0),
    COALESCE(sku.tech_size, 'UNKNOWN'),
    costs.cost_price
FROM core.dim_sku AS sku
LEFT JOIN mart.dim_cards AS cards USING (nm_id)
LEFT JOIN LATERAL (
    SELECT cost_price
    FROM core.dim_cost_prices AS prices
    WHERE prices.barcode = sku.barcode
      AND CURRENT_DATE BETWEEN prices.valid_from AND COALESCE(prices.valid_to, DATE 'infinity')
    ORDER BY prices.valid_from DESC
    LIMIT 1
) AS costs ON TRUE
ON CONFLICT (barcode) DO UPDATE SET
    nm_id = EXCLUDED.nm_id,
    chrt_id = EXCLUDED.chrt_id,
    tech_size = EXCLUDED.tech_size,
    current_cost_price = EXCLUDED.current_cost_price;

INSERT INTO mart.dim_sku (barcode, nm_id, chrt_id, tech_size, current_cost_price)
VALUES ('UNKNOWN', 0, 0, 'UNKNOWN', 0)
ON CONFLICT (barcode) DO UPDATE SET
    nm_id = EXCLUDED.nm_id,
    chrt_id = EXCLUDED.chrt_id,
    tech_size = EXCLUDED.tech_size,
    current_cost_price = EXCLUDED.current_cost_price;
