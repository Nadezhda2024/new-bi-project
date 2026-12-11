-- Создаём таблицу ежедневных остатков по товарам и складам.
CREATE TABLE IF NOT EXISTS core.fct_stocks (
    snapshot_date DATE NOT NULL,
    chrt_id BIGINT NOT NULL,
    nm_id BIGINT,
    barcode TEXT,
    supplier_article TEXT,
    subject_name TEXT,
    warehouse_name TEXT,
    warehouse_id BIGINT NOT NULL,
    quantity INTEGER,
    in_way_to_client INTEGER,
    in_way_from_client INTEGER,
    quantity_full INTEGER,
    price NUMERIC(12, 2),
    discount INTEGER,
    cost_price NUMERIC(14, 2),
    PRIMARY KEY (chrt_id, warehouse_id, snapshot_date)
);

ALTER TABLE core.fct_stocks
ALTER COLUMN cost_price TYPE NUMERIC(14, 2)
USING cost_price::NUMERIC(14, 2);

-- Очищаем таблицу перед полной загрузкой.
TRUNCATE TABLE core.fct_stocks;

-- Загружаем остатки, дополняя сведения о товарах и их себестоимости.
INSERT INTO core.fct_stocks (
    snapshot_date,
    chrt_id,
    nm_id,
    barcode,
    supplier_article,
    subject_name,
    warehouse_name,
    warehouse_id,
    quantity,
    in_way_to_client,
    in_way_from_client,
    quantity_full,
    price,
    discount,
    cost_price
)
SELECT
    stocks.snapshot_date,
    stocks.chrt_id,
    stocks.nm_id,
    products.barcode,
    products.supplier_article,
    products.subject_name,
    TRIM(stocks.warehouse_name) AS warehouse_name,
    stocks.warehouse_id,
    stocks.quantity,
    stocks.in_way_to_client,
    stocks.in_way_from_client,
    COALESCE(stocks.quantity, 0)
        + COALESCE(stocks.in_way_to_client, 0)
        + COALESCE(stocks.in_way_from_client, 0) AS quantity_full,
    NULL::NUMERIC(12, 2) AS price,
    NULL::INTEGER AS discount,
    costs.cost_price
FROM staging.stocks AS stocks
LEFT JOIN LATERAL (
    SELECT
        product.barcode,
        product.supplier_article,
        product.subject_name
    FROM core.dim_products AS product
    WHERE product.chrt_id = stocks.chrt_id
    ORDER BY product.barcode
    LIMIT 1
) AS products ON TRUE
LEFT JOIN core.dim_cost_prices AS costs
    ON costs.barcode = products.barcode
   AND stocks.snapshot_date BETWEEN costs.valid_from AND costs.valid_to;

-- Описываем назначение таблицы и её полей.
COMMENT ON TABLE core.fct_stocks IS 'Ежедневные остатки товаров по складам.';
COMMENT ON COLUMN core.fct_stocks.snapshot_date IS 'Дата снимка остатков.';
COMMENT ON COLUMN core.fct_stocks.chrt_id IS 'Идентификатор размера товара.';
COMMENT ON COLUMN core.fct_stocks.nm_id IS 'Артикул товара Wildberries.';
COMMENT ON COLUMN core.fct_stocks.barcode IS 'Штрихкод из справочника товаров.';
COMMENT ON COLUMN core.fct_stocks.supplier_article IS 'Артикул продавца.';
COMMENT ON COLUMN core.fct_stocks.subject_name IS 'Название предмета товара.';
COMMENT ON COLUMN core.fct_stocks.warehouse_name IS 'Название склада.';
COMMENT ON COLUMN core.fct_stocks.warehouse_id IS 'Идентификатор склада.';
COMMENT ON COLUMN core.fct_stocks.quantity IS 'Доступное количество товара.';
COMMENT ON COLUMN core.fct_stocks.in_way_to_client IS 'Количество товара в пути к клиенту.';
COMMENT ON COLUMN core.fct_stocks.in_way_from_client IS 'Количество товара в пути от клиента.';
COMMENT ON COLUMN core.fct_stocks.quantity_full IS 'Количество товара с учётом перемещения.';
COMMENT ON COLUMN core.fct_stocks.price IS 'Цена товара; в источнике остатков отсутствует.';
COMMENT ON COLUMN core.fct_stocks.discount IS 'Скидка товара; в источнике остатков отсутствует.';
COMMENT ON COLUMN core.fct_stocks.cost_price IS 'Закупочная цена на дату снимка.';

-- Выдаём пользователю права на таблицу.
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE core.fct_stocks TO wb_user;
