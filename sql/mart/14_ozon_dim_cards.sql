DROP TABLE IF EXISTS mart.ozon_dim_cards CASCADE;

CREATE TABLE mart.ozon_dim_cards (
    sku BIGINT PRIMARY KEY,
    product_id BIGINT NOT NULL,
    offer_id TEXT,
    name TEXT,
    barcode TEXT,
    price NUMERIC(16, 2),
    is_archived BOOLEAN,
    current_cost_price NUMERIC(16, 2),
    primary_image TEXT,
    content_rating NUMERIC(5, 2),
    media_rating INTEGER,
    text_rating INTEGER,
    attributes_rating INTEGER,
    photos_count INTEGER,
    has_video BOOLEAN,
    has_8_plus_images BOOLEAN,
    has_rich_content BOOLEAN,
    has_70_plus_attributes BOOLEAN,
    filled_attributes_count INTEGER,
    default_attributes_count INTEGER,
    title_length INTEGER,
    description_length INTEGER,
    improve_tips TEXT,
    is_content_ready BOOLEAN
);

INSERT INTO mart.ozon_dim_cards (
    sku, product_id, offer_id, name, barcode, price,
    is_archived, current_cost_price, primary_image, content_rating,
    media_rating, text_rating, attributes_rating, photos_count,
    has_video, has_8_plus_images, has_rich_content,
    has_70_plus_attributes, filled_attributes_count,
    default_attributes_count, title_length, description_length,
    improve_tips, is_content_ready
)
SELECT
    cards.sku,
    cards.product_id,
    cards.offer_id,
    cards.name,
    cards.barcode,
    cards.price,
    cards.is_archived,
    costs.cost_price,
    attrs.primary_image,
    ratings.content_rating,
    ratings.media_rating,
    ratings.text_rating,
    ratings.attributes_rating,
    COALESCE(attrs.photos_count, 0) AS photos_count,
    COALESCE(ratings.has_video, FALSE) AS has_video,
    COALESCE(ratings.has_8_plus_images, FALSE) AS has_8_plus_images,
    COALESCE(ratings.has_rich_content, FALSE) AS has_rich_content,
    COALESCE(
        ratings.has_70_plus_attributes,
        FALSE
    ) AS has_70_plus_attributes,
    COALESCE(attrs.filled_attributes_count, 0) AS filled_attributes_count,
    COALESCE(attrs.default_attributes_count, 0) AS default_attributes_count,
    COALESCE(attrs.title_length, 0) AS title_length,
    COALESCE(attrs.description_length, 0) AS description_length,
    ratings.improve_tips,
    (
        COALESCE(ratings.content_rating, 0) >= 80
        AND COALESCE(attrs.photos_count, 0) >= 5
        AND COALESCE(ratings.has_video, FALSE)
    ) AS is_content_ready
FROM core.ozon_dim_cards AS cards
LEFT JOIN core.ozon_product_attributes AS attrs
    ON attrs.product_id = cards.product_id
LEFT JOIN core.ozon_product_rating AS ratings
    ON ratings.sku = cards.sku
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
    0,
    NULL,
    NULL,
    NULL,
    NULL,
    NULL,
    0,
    FALSE,
    FALSE,
    FALSE,
    FALSE,
    0,
    0,
    0,
    0,
    NULL,
    FALSE;
