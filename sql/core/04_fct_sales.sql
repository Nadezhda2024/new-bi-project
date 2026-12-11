-- Создаём таблицу фактов продаж и возвратов.
CREATE TABLE IF NOT EXISTS core.fct_sales (
    sale_id TEXT PRIMARY KEY,
    srid TEXT,
    sale_date TIMESTAMP,
    last_change_date TIMESTAMP,
    barcode TEXT,
    nm_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    tech_size TEXT,
    warehouse_name TEXT,
    region_name TEXT,
    total_price NUMERIC(12, 2),
    discount_percent INTEGER,
    price_with_disc NUMERIC(12, 2),
    finished_price NUMERIC(12, 2),
    for_pay NUMERIC(12, 2),
    is_return BOOLEAN,
    cost_price NUMERIC(14, 2)
);

ALTER TABLE core.fct_sales
ALTER COLUMN cost_price TYPE NUMERIC(14, 2)
USING cost_price::NUMERIC(14, 2);

-- Очищаем таблицу перед полной загрузкой.
TRUNCATE TABLE core.fct_sales;

-- Оставляем по одной записи на продажу и дополняем её данными справочников.
WITH unique_sales AS (
    SELECT DISTINCT ON (TRIM(sales.sale_id))
        sales.*
    FROM staging.sales AS sales
    WHERE sales.sale_id IS NOT NULL
      AND TRIM(sales.sale_id) <> ''
    ORDER BY TRIM(sales.sale_id), sales.last_change_date DESC NULLS LAST
)
INSERT INTO core.fct_sales (
    sale_id,
    srid,
    sale_date,
    last_change_date,
    barcode,
    nm_id,
    supplier_article,
    subject_name,
    tech_size,
    warehouse_name,
    region_name,
    total_price,
    discount_percent,
    price_with_disc,
    finished_price,
    for_pay,
    is_return,
    cost_price
)
SELECT
    TRIM(sales.sale_id) AS sale_id,
    TRIM(sales.srid) AS srid,
    sales.date AS sale_date,
    sales.last_change_date,
    TRIM(sales.barcode) AS barcode,
    sales.nm_id,
    COALESCE(NULLIF(TRIM(sales.supplier_article), ''), products.supplier_article)
        AS supplier_article,
    COALESCE(NULLIF(TRIM(sales.subject), ''), products.subject_name)
        AS subject_name,
    TRIM(sales.tech_size) AS tech_size,
    TRIM(sales.warehouse_name) AS warehouse_name,
    TRIM(sales.region_name) AS region_name,
    sales.total_price,
    sales.discount_percent,
    sales.price_with_disc,
    sales.finished_price,
    sales.for_pay,
    UPPER(TRIM(sales.sale_id)) LIKE 'R%' AS is_return,
    costs.cost_price
FROM unique_sales AS sales
LEFT JOIN core.dim_products AS products
    ON products.barcode = TRIM(sales.barcode)
LEFT JOIN core.dim_cost_prices AS costs
    ON costs.barcode = TRIM(sales.barcode)
   AND sales.date::DATE BETWEEN costs.valid_from AND costs.valid_to;

-- Описываем назначение таблицы и её полей.
COMMENT ON TABLE core.fct_sales IS 'Продажи и возвраты для аналитики и расчёта юнит-экономики.';
COMMENT ON COLUMN core.fct_sales.sale_id IS 'Уникальный идентификатор продажи или возврата.';
COMMENT ON COLUMN core.fct_sales.srid IS 'Идентификатор заказа.';
COMMENT ON COLUMN core.fct_sales.sale_date IS 'Дата и время продажи.';
COMMENT ON COLUMN core.fct_sales.last_change_date IS 'Дата последнего изменения записи.';
COMMENT ON COLUMN core.fct_sales.barcode IS 'Штрихкод товара.';
COMMENT ON COLUMN core.fct_sales.nm_id IS 'Артикул товара Wildberries.';
COMMENT ON COLUMN core.fct_sales.supplier_article IS 'Артикул продавца.';
COMMENT ON COLUMN core.fct_sales.subject_name IS 'Название предмета товара.';
COMMENT ON COLUMN core.fct_sales.tech_size IS 'Размер товара.';
COMMENT ON COLUMN core.fct_sales.warehouse_name IS 'Название склада.';
COMMENT ON COLUMN core.fct_sales.region_name IS 'Регион продажи.';
COMMENT ON COLUMN core.fct_sales.total_price IS 'Цена товара до скидок.';
COMMENT ON COLUMN core.fct_sales.discount_percent IS 'Процент скидки продавца.';
COMMENT ON COLUMN core.fct_sales.price_with_disc IS 'Цена после скидки продавца.';
COMMENT ON COLUMN core.fct_sales.finished_price IS 'Фактическая цена для покупателя.';
COMMENT ON COLUMN core.fct_sales.for_pay IS 'Сумма к перечислению продавцу.';
COMMENT ON COLUMN core.fct_sales.is_return IS 'Признак возврата по идентификатору sale_id.';
COMMENT ON COLUMN core.fct_sales.cost_price IS 'Закупочная цена на дату продажи.';

-- Выдаём пользователю права на таблицу.
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE core.fct_sales TO wb_user;
