CREATE TABLE IF NOT EXISTS mart.fct_orders (
    srid TEXT PRIMARY KEY,
    order_date DATE NOT NULL,
    order_time TIME NOT NULL,
    barcode TEXT NOT NULL,
    nm_id BIGINT,
    warehouse_geo_key TEXT NOT NULL,
    region_geo_key TEXT NOT NULL,
    fulfillment_type TEXT,
    is_local_order INTEGER NOT NULL,
    total_price NUMERIC(12, 2) NOT NULL,
    discount_percent INTEGER NOT NULL,
    price_with_disc NUMERIC(12, 2) NOT NULL,
    finished_price NUMERIC(12, 2) NOT NULL,
    cost_price NUMERIC(14, 2) NOT NULL,
    is_cancel INTEGER NOT NULL,
    cancel_date DATE
);

TRUNCATE TABLE mart.fct_orders;

WITH order_base AS (
    SELECT
        o.srid,
        o.order_date,
        'warehouse:' || COALESCE(NULLIF(BTRIM(o.warehouse_name), ''), 'Не указан')
            AS warehouse_geo_key,
        'region:' || COALESCE(NULLIF(BTRIM(o.region_name), ''), 'Не указан')
            AS region_geo_key,
        COALESCE(NULLIF(BTRIM(o.barcode), ''), 'NO_SKU') AS barcode,
        o.nm_id,
        o.total_price,
        o.discount_percent,
        o.price_with_disc,
        o.finished_price,
        o.cost_price,
        o.is_cancel,
        o.cancel_date
    FROM core.fct_orders AS o
),
prepared AS (
    SELECT
        base.srid,
        base.order_date::DATE AS order_date,
        DATE_TRUNC('second', base.order_date)::TIME AS order_time,
        base.barcode,
        base.nm_id,
        base.warehouse_geo_key,
        base.region_geo_key,
        COALESCE(
            warehouse_geo.warehouse_type,
            CASE
                WHEN BTRIM(REPLACE(base.warehouse_geo_key, 'warehouse:', ''))
                    ILIKE '%Маркетплейс%'
                  OR BTRIM(REPLACE(base.warehouse_geo_key, 'warehouse:', ''))
                    ILIKE '%Склад продавца%' THEN 'FBS'
                ELSE 'FBO'
            END
        ) AS fulfillment_type,
        warehouse_geo.region_name AS warehouse_region,
        region_geo.region_name AS region_name,
        COALESCE(base.total_price, 0)::NUMERIC(12, 2) AS total_price,
        COALESCE(base.discount_percent, 0)::INTEGER AS discount_percent,
        COALESCE(base.price_with_disc, 0)::NUMERIC(12, 2) AS price_with_disc,
        COALESCE(base.finished_price, 0)::NUMERIC(12, 2) AS finished_price,
        COALESCE(base.cost_price, 0)::NUMERIC(14, 2) AS cost_price,
        CASE WHEN base.is_cancel THEN 1 ELSE 0 END AS is_cancel,
        base.cancel_date::DATE AS cancel_date
    FROM order_base AS base
    LEFT JOIN mart.dim_geography AS warehouse_geo
        ON warehouse_geo.geo_key = base.warehouse_geo_key
       AND warehouse_geo.location_type = 'warehouse'
    LEFT JOIN mart.dim_geography AS region_geo
        ON region_geo.geo_key = base.region_geo_key
       AND region_geo.location_type = 'region'
)
INSERT INTO mart.fct_orders (
    srid,
    order_date,
    order_time,
    barcode,
    nm_id,
    warehouse_geo_key,
    region_geo_key,
    fulfillment_type,
    is_local_order,
    total_price,
    discount_percent,
    price_with_disc,
    finished_price,
    cost_price,
    is_cancel,
    cancel_date
)
SELECT
    srid,
    order_date,
    order_time,
    barcode,
    nm_id,
    warehouse_geo_key,
    region_geo_key,
    fulfillment_type,
    CASE
        WHEN warehouse_region IS NOT NULL
         AND region_name IS NOT NULL
         AND (
             warehouse_region = region_name
             OR (
                 warehouse_region IN ('Москва', 'Московская область')
                 AND region_name IN ('Москва', 'Московская область')
             )
         ) THEN 1
        ELSE 0
    END AS is_local_order,
    total_price,
    discount_percent,
    price_with_disc,
    finished_price,
    cost_price,
    is_cancel,
    cancel_date
FROM prepared;

DO $$
DECLARE
    duplicate_srids BIGINT;
    fact_order_rows BIGINT;
    core_order_rows BIGINT;
BEGIN
    SELECT COUNT(*) INTO duplicate_srids
    FROM (
        SELECT srid
        FROM mart.fct_orders
        GROUP BY srid
        HAVING COUNT(*) > 1
    ) AS duplicates;

    SELECT COUNT(*) INTO fact_order_rows
    FROM mart.fct_orders;

    SELECT COUNT(*) INTO core_order_rows
    FROM core.fct_orders;

    IF duplicate_srids <> 0 THEN
        RAISE EXCEPTION 'mart.fct_orders contains % duplicate srids', duplicate_srids;
    END IF;

    IF fact_order_rows <> core_order_rows THEN
        RAISE EXCEPTION 'mart.fct_orders row count (%) differs from core.fct_orders (%)',
            fact_order_rows, core_order_rows;
    END IF;
END
$$;

COMMENT ON TABLE mart.fct_orders IS
    'Ежедневная фактовая таблица заказов для расчёта тепловых карт и индекса локализации.';
COMMENT ON COLUMN mart.fct_orders.order_date IS
    'Дата заказа, связанная со справочником mart.dim_date.';
COMMENT ON COLUMN mart.fct_orders.order_time IS
    'Время заказа до секунды, связанное со справочником mart.dim_times.';
COMMENT ON COLUMN mart.fct_orders.barcode IS
    'Штрихкод товара или техническое значение NO_SKU.';
COMMENT ON COLUMN mart.fct_orders.warehouse_geo_key IS
    'Ключ склада вида warehouse:<название>.';
COMMENT ON COLUMN mart.fct_orders.region_geo_key IS
    'Ключ региона покупателя вида region:<название>.';
COMMENT ON COLUMN mart.fct_orders.is_local_order IS
    '1, если нормализованный регион склада совпадает с регионом покупателя, иначе 0.';

ALTER TABLE mart.fct_orders OWNER TO wb_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE mart.fct_orders TO wb_user;
