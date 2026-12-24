DROP TABLE IF EXISTS core.ozon_product_rating CASCADE;

CREATE TABLE core.ozon_product_rating AS
SELECT
    sku,
    rating AS content_rating,
    (
        SELECT (g->>'rating')::INTEGER
        FROM jsonb_array_elements(groups) AS g
        WHERE g->>'key' = 'media'
        LIMIT 1
    ) AS media_rating,
    (
        SELECT (g->>'rating')::INTEGER
        FROM jsonb_array_elements(groups) AS g
        WHERE g->>'key' = 'text'
        LIMIT 1
    ) AS text_rating,
    (
        SELECT (g->>'rating')::INTEGER
        FROM jsonb_array_elements(groups) AS g
        WHERE g->>'key' = 'other_attributes'
        LIMIT 1
    ) AS attributes_rating,
    COALESCE(
        (
            SELECT BOOL_OR((c->>'fulfilled')::BOOLEAN)
            FROM jsonb_array_elements(groups) AS g,
                 jsonb_array_elements(g->'conditions') AS c
            WHERE g->>'key' = 'media'
              AND c->>'key' = 'media_video_or_video_cover'
        ),
        FALSE
    ) AS has_video,
    COALESCE(
        (
            SELECT BOOL_OR((c->>'fulfilled')::BOOLEAN)
            FROM jsonb_array_elements(groups) AS g,
                 jsonb_array_elements(g->'conditions') AS c
            WHERE g->>'key' = 'media'
              AND c->>'key' = 'media_images_8+'
        ),
        FALSE
    ) AS has_8_plus_images,
    COALESCE(
        (
            SELECT BOOL_OR((c->>'fulfilled')::BOOLEAN)
            FROM jsonb_array_elements(groups) AS g,
                 jsonb_array_elements(g->'conditions') AS c
            WHERE g->>'key' = 'text'
              AND c->>'key' = 'text_rich'
        ),
        FALSE
    ) AS has_rich_content,
    COALESCE(
        (
            SELECT BOOL_OR((c->>'fulfilled')::BOOLEAN)
            FROM jsonb_array_elements(groups) AS g,
                 jsonb_array_elements(g->'conditions') AS c
            WHERE g->>'key' = 'other_attributes'
              AND c->>'key' = 'other_70_percent'
        ),
        FALSE
    ) AS has_70_plus_attributes,
    (
        SELECT STRING_AGG(ia->>'name', '; ')
        FROM jsonb_array_elements(groups) AS g,
             jsonb_array_elements(g->'improve_attributes') AS ia
    ) AS improve_tips
FROM staging.ozon_product_rating;
