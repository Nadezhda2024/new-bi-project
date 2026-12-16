DROP TABLE IF EXISTS core.fct_orders CASCADE;

CREATE TABLE core.fct_orders (
    srid TEXT PRIMARY KEY,
    date TIMESTAMP,
    last_change_date TIMESTAMP,
    warehouse_name TEXT,
    warehouse_type TEXT,
    country_name TEXT,
    oblast_okrug_name TEXT,
    region_name TEXT,
    supplier_article TEXT,
    nm_id BIGINT,
    barcode TEXT,
    category TEXT,
    subject TEXT,
    brand TEXT,
    tech_size TEXT,
    income_id BIGINT,
    is_supply BOOLEAN,
    is_realization BOOLEAN,
    total_price NUMERIC,
    discount_percent INTEGER,
    spp NUMERIC,
    finished_price NUMERIC,
    price_with_disc NUMERIC,
    is_cancel BOOLEAN,
    cancel_date TIMESTAMP,
    sticker TEXT,
    g_number TEXT
);

WITH latest_orders AS (
    SELECT DISTINCT ON (orders.srid) orders.*
    FROM staging.orders AS orders
    WHERE orders.srid IS NOT NULL
    ORDER BY orders.srid, orders.last_change_date DESC NULLS LAST
)
INSERT INTO core.fct_orders (
    srid, date, last_change_date, warehouse_name, warehouse_type, country_name,
    oblast_okrug_name, region_name, supplier_article, nm_id, barcode, category,
    subject, brand, tech_size, income_id, is_supply, is_realization, total_price,
    discount_percent, spp, finished_price, price_with_disc, is_cancel, cancel_date,
    sticker, g_number
)
SELECT
    orders.srid, orders.date, orders.last_change_date, orders.warehouse_name,
    orders.warehouse_type, orders.country_name, orders.oblast_okrug_name,
    orders.region_name, COALESCE(orders.supplier_article, cards.vendor_code),
    orders.nm_id, orders.barcode, orders.category, orders.subject, orders.brand,
    orders.tech_size, orders.income_id, orders.is_supply, orders.is_realization,
    orders.total_price, orders.discount_percent, orders.spp, orders.finished_price,
    orders.price_with_disc, orders.is_cancel, orders.cancel_date, orders.sticker,
    orders.g_number
FROM latest_orders AS orders
LEFT JOIN core.dim_cards AS cards USING (nm_id)
ON CONFLICT (srid) DO UPDATE SET
    date = EXCLUDED.date,
    last_change_date = EXCLUDED.last_change_date,
    warehouse_name = EXCLUDED.warehouse_name,
    warehouse_type = EXCLUDED.warehouse_type,
    country_name = EXCLUDED.country_name,
    oblast_okrug_name = EXCLUDED.oblast_okrug_name,
    region_name = EXCLUDED.region_name,
    supplier_article = EXCLUDED.supplier_article,
    nm_id = EXCLUDED.nm_id,
    barcode = EXCLUDED.barcode,
    category = EXCLUDED.category,
    subject = EXCLUDED.subject,
    brand = EXCLUDED.brand,
    tech_size = EXCLUDED.tech_size,
    income_id = EXCLUDED.income_id,
    is_supply = EXCLUDED.is_supply,
    is_realization = EXCLUDED.is_realization,
    total_price = EXCLUDED.total_price,
    discount_percent = EXCLUDED.discount_percent,
    spp = EXCLUDED.spp,
    finished_price = EXCLUDED.finished_price,
    price_with_disc = EXCLUDED.price_with_disc,
    is_cancel = EXCLUDED.is_cancel,
    cancel_date = EXCLUDED.cancel_date,
    sticker = EXCLUDED.sticker,
    g_number = EXCLUDED.g_number;
