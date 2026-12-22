DROP TABLE IF EXISTS mart.ozon_dim_cards CASCADE;

CREATE TABLE mart.ozon_dim_cards (
    sku BIGINT PRIMARY KEY,
    product_id BIGINT NOT NULL,
    offer_id TEXT,
    name TEXT,
    barcode TEXT,
    price NUMERIC(16, 2),
    is_archived BOOLEAN,
    current_cost_price NUMERIC(16, 2)
);

INSERT INTO mart.ozon_dim_cards (
    sku, product_id, offer_id, name, barcode, price,
    is_archived, current_cost_price
)
SELECT
    cards.sku,
    cards.product_id,
    cards.offer_id,
    cards.name,
    cards.barcode,
    cards.price,
    cards.is_archived,
    costs.cost_price
FROM core.ozon_dim_cards AS cards
LEFT JOIN LATERAL (
    SELECT prices.cost_price
    FROM core.dim_cost_prices AS prices
    WHERE prices.barcode = cards.barcode
      AND CURRENT_DATE BETWEEN prices.valid_from
          AND COALESCE(prices.valid_to, DATE 'infinity')
    ORDER BY prices.valid_from DESC
    LIMIT 1
) AS costs ON TRUE
WHERE cards.sku <> 0

UNION ALL

SELECT
    0,
    0,
    'UNKNOWN',
    'Без привязки к товару (Ozon)',
    'UNKNOWN',
    0,
    FALSE,
    0;
