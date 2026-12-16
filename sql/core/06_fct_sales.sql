DROP TABLE IF EXISTS core.fct_sales CASCADE;

CREATE TABLE core.fct_sales (
    sale_id TEXT PRIMARY KEY,
    srid TEXT,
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
    payment_sale_amount NUMERIC,
    for_pay NUMERIC,
    finished_price NUMERIC,
    price_with_disc NUMERIC,
    sticker TEXT,
    g_number TEXT
);

INSERT INTO core.fct_sales (
    sale_id, srid, date, last_change_date, warehouse_name, warehouse_type,
    country_name, oblast_okrug_name, region_name, supplier_article, nm_id, barcode,
    category, subject, brand, tech_size, income_id, is_supply, is_realization,
    total_price, discount_percent, spp, payment_sale_amount, for_pay, finished_price,
    price_with_disc, sticker, g_number
)
SELECT
    sales.sale_id, sales.srid, sales.date, sales.last_change_date,
    sales.warehouse_name, sales.warehouse_type, sales.country_name,
    sales.oblast_okrug_name, sales.region_name,
    COALESCE(sales.supplier_article, cards.vendor_code), sales.nm_id, sales.barcode,
    sales.category, sales.subject, sales.brand, sales.tech_size, sales.income_id,
    sales.is_supply, sales.is_realization, sales.total_price, sales.discount_percent,
    sales.spp, sales.payment_sale_amount, sales.for_pay, sales.finished_price,
    sales.price_with_disc, sales.sticker, sales.g_number
FROM staging.sales AS sales
LEFT JOIN core.dim_cards AS cards USING (nm_id)
ON CONFLICT (sale_id) DO UPDATE SET
    srid = EXCLUDED.srid,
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
    payment_sale_amount = EXCLUDED.payment_sale_amount,
    for_pay = EXCLUDED.for_pay,
    finished_price = EXCLUDED.finished_price,
    price_with_disc = EXCLUDED.price_with_disc,
    sticker = EXCLUDED.sticker,
    g_number = EXCLUDED.g_number;
