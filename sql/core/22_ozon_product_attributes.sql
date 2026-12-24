DROP TABLE IF EXISTS core.ozon_product_attributes CASCADE;

CREATE TABLE core.ozon_product_attributes AS
SELECT
    product_id,
    sku,
    offer_id,
    NULLIF(BTRIM(primary_image), '') AS primary_image,
    (
        CASE
            WHEN NULLIF(BTRIM(primary_image), '') IS NOT NULL THEN 1
            ELSE 0
        END
        + COALESCE(jsonb_array_length(images), 0)
    )::INTEGER AS photos_count,
    COALESCE(jsonb_array_length(attributes), 0)::INTEGER AS filled_attributes_count,
    COALESCE(
        jsonb_array_length(attributes_with_defaults),
        0
    )::INTEGER AS default_attributes_count,
    COALESCE(LENGTH(BTRIM(name)), 0)::INTEGER AS title_length,
    COALESCE(
        (
            SELECT MAX(LENGTH(v->>'value'))
            FROM jsonb_array_elements(attributes) AS a,
                 jsonb_array_elements(a->'values') AS v
            WHERE (a->>'id')::INT = 4191
        ),
        0
    )::INTEGER AS description_length
FROM staging.ozon_product_attributes;
