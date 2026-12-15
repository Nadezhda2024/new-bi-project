CREATE TABLE IF NOT EXISTS mart.dim_geography (
    geo_key TEXT PRIMARY KEY,
    location_type TEXT NOT NULL,
    warehouse_or_region TEXT NOT NULL,
    region_name TEXT NOT NULL,
    oblast_okrug_name TEXT NOT NULL,
    country_name TEXT NOT NULL,
    warehouse_type TEXT
);

ALTER TABLE mart.dim_geography
    DROP COLUMN IF EXISTS location_name,
    DROP COLUMN IF EXISTS normalized_region,
    DROP COLUMN IF EXISTS federal_district,
    DROP COLUMN IF EXISTS fulfillment_type;

ALTER TABLE mart.dim_geography
    ADD COLUMN IF NOT EXISTS warehouse_or_region TEXT,
    ADD COLUMN IF NOT EXISTS region_name TEXT,
    ADD COLUMN IF NOT EXISTS oblast_okrug_name TEXT,
    ADD COLUMN IF NOT EXISTS country_name TEXT,
    ADD COLUMN IF NOT EXISTS warehouse_type TEXT;

TRUNCATE TABLE mart.dim_geography;

WITH warehouse_values AS (
    SELECT DISTINCT TRIM(warehouse_name) AS warehouse_name
    FROM core.fct_orders
    WHERE warehouse_name IS NOT NULL AND TRIM(warehouse_name) <> ''
    UNION
    SELECT DISTINCT TRIM(warehouse_name)
    FROM core.fct_stocks
    WHERE warehouse_name IS NOT NULL AND TRIM(warehouse_name) <> ''
),
region_rows AS (
    SELECT
        TRIM(region_name) AS region_name,
        COALESCE(NULLIF(TRIM(oblast_okrug_name), ''), 'Не указано') AS oblast_okrug_name,
        COALESCE(NULLIF(TRIM(country_name), ''), 'Не указано') AS country_name,
        last_change_date,
        srid,
        COUNT(*) OVER (
            PARTITION BY TRIM(region_name),
                         COALESCE(NULLIF(TRIM(oblast_okrug_name), ''), 'Не указано'),
                         COALESCE(NULLIF(TRIM(country_name), ''), 'Не указано')
        ) AS frequency
    FROM core.fct_orders
    WHERE region_name IS NOT NULL AND TRIM(region_name) <> ''
),
region_meta AS (
    SELECT DISTINCT ON (region_name)
        region_name,
        oblast_okrug_name,
        country_name
    FROM region_rows
    ORDER BY region_name,
             frequency DESC,
             last_change_date DESC NULLS LAST,
             srid DESC
),
warehouse_core_map AS (
    SELECT
        TRIM(warehouse_name) AS warehouse_name,
        COALESCE(NULLIF(TRIM(region_name), ''), 'Не указано') AS region_name,
        COALESCE(NULLIF(TRIM(oblast_okrug_name), ''), 'Не указано') AS oblast_okrug_name,
        COALESCE(NULLIF(TRIM(country_name), ''), 'Не указано') AS country_name,
        CASE UPPER(TRIM(warehouse_type))
            WHEN 'FBS' THEN 'FBS'
            WHEN 'FBO' THEN 'FBO'
            ELSE NULL
        END AS warehouse_type,
        COUNT(*) OVER (
            PARTITION BY TRIM(warehouse_name),
                         TRIM(region_name),
                         TRIM(oblast_okrug_name),
                         TRIM(country_name)
        ) AS frequency,
        1 AS map_priority,
        last_change_date
    FROM core.fct_orders
    WHERE warehouse_name IS NOT NULL AND TRIM(warehouse_name) <> ''
),
warehouse_stock_map AS (
    SELECT
        TRIM(s.warehouse_name) AS warehouse_name,
        COALESCE(NULLIF(TRIM(s.region_name), ''), 'Не указано') AS region_name,
        'Не указано' AS oblast_okrug_name,
        'Не указано' AS country_name,
        CASE LOWER(TRIM(s.stock_type))
            WHEN 'seller' THEN 'FBS'
            WHEN 'wb' THEN 'FBO'
            ELSE NULL
        END AS warehouse_type,
        COUNT(*) OVER (PARTITION BY TRIM(s.warehouse_name), TRIM(s.region_name)) AS frequency,
        2 AS map_priority,
        s.snapshot_date::TIMESTAMP AS last_change_date
    FROM staging.stocks AS s
    WHERE s.warehouse_name IS NOT NULL AND TRIM(s.warehouse_name) <> ''
),
warehouse_root_map AS (
    SELECT DISTINCT
        w.warehouse_name,
        r.region_name,
        r.oblast_okrug_name,
        r.country_name,
        NULL::TEXT AS warehouse_type,
        1 AS frequency,
        3 AS map_priority,
        NULL::TIMESTAMP AS last_change_date
    FROM warehouse_values AS w
    CROSS JOIN region_meta AS r
    WHERE EXISTS (
        SELECT 1
        FROM UNNEST(STRING_TO_ARRAY(r.region_name, ' ')) AS roots(root)
        WHERE CHAR_LENGTH(BTRIM(roots.root)) >= 4
          AND w.warehouse_name ILIKE '%' || BTRIM(roots.root, ',-.') || '%'
    )
),
warehouse_ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (
               PARTITION BY warehouse_name
               ORDER BY map_priority,
                        frequency DESC,
                        last_change_date DESC NULLS LAST
           ) AS rn
    FROM (
        SELECT * FROM warehouse_core_map
        UNION ALL
        SELECT * FROM warehouse_stock_map
        UNION ALL
        SELECT * FROM warehouse_root_map
    ) AS warehouse_maps
),
warehouse_meta AS (
    SELECT warehouse_name, region_name, oblast_okrug_name, country_name, warehouse_type
    FROM warehouse_ranked
    WHERE rn = 1
),
locations AS (
    SELECT 'warehouse'::TEXT AS location_type, warehouse_name AS warehouse_or_region
    FROM warehouse_values
    UNION ALL
    SELECT 'region'::TEXT, region_name
    FROM region_meta
    UNION ALL
    SELECT 'warehouse'::TEXT, 'Не указано'
    UNION ALL
    SELECT 'region'::TEXT, 'Не указано'
)
INSERT INTO mart.dim_geography (
    geo_key, location_type, warehouse_or_region,
    region_name, oblast_okrug_name, country_name, warehouse_type
)
SELECT
    l.location_type || ':' || l.warehouse_or_region,
    l.location_type,
    l.warehouse_or_region,
    CASE
        WHEN l.location_type = 'region' THEN l.warehouse_or_region
        ELSE COALESCE(wm.region_name, 'Не указано')
    END,
    CASE
        WHEN l.location_type = 'region' THEN COALESCE(rm.oblast_okrug_name, 'Не указано')
        ELSE COALESCE(wm.oblast_okrug_name, 'Не указано')
    END,
    CASE
        WHEN l.location_type = 'region' THEN COALESCE(rm.country_name, 'Не указано')
        ELSE COALESCE(wm.country_name, 'Не указано')
    END,
    CASE
        WHEN l.location_type = 'region' THEN NULL
        WHEN wm.warehouse_type IN ('FBO', 'FBS') THEN wm.warehouse_type
        WHEN l.warehouse_or_region ILIKE '%Маркетплейс%'
          OR l.warehouse_or_region ILIKE '%Склад продавца%' THEN 'FBS'
        ELSE 'FBO'
    END
FROM locations AS l
LEFT JOIN warehouse_meta AS wm
    ON wm.warehouse_name = l.warehouse_or_region
   AND l.location_type = 'warehouse'
LEFT JOIN region_meta AS rm
    ON rm.region_name = l.warehouse_or_region
   AND l.location_type = 'region';

DO $$
DECLARE duplicate_geo_keys BIGINT;
BEGIN
    SELECT COUNT(*) INTO duplicate_geo_keys
    FROM (
        SELECT geo_key
        FROM mart.dim_geography
        GROUP BY geo_key
        HAVING COUNT(*) > 1
    ) AS duplicates;

    IF duplicate_geo_keys <> 0 THEN
        RAISE EXCEPTION 'mart.dim_geography contains % duplicate geo_key values',
            duplicate_geo_keys;
    END IF;
END
$$;

COMMENT ON TABLE mart.dim_geography IS
    'Справочник географии складов и регионов покупателей по оригинальным полям Wildberries.';
COMMENT ON COLUMN mart.dim_geography.geo_key IS
    'Ключ вида warehouse:<название> или region:<название>.';
COMMENT ON COLUMN mart.dim_geography.warehouse_or_region IS
    'Название склада для warehouse или название региона для region.';
COMMENT ON COLUMN mart.dim_geography.region_name IS
    'Название региона доставки или динамически сопоставленный регион склада.';
COMMENT ON COLUMN mart.dim_geography.oblast_okrug_name IS
    'Значение WB oblast_okrug_name.';
COMMENT ON COLUMN mart.dim_geography.country_name IS
    'Значение WB country_name.';
COMMENT ON COLUMN mart.dim_geography.warehouse_type IS
    'Тип исполнения склада: FBO или FBS.';

ALTER TABLE mart.dim_geography OWNER TO wb_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE mart.dim_geography TO wb_user;
