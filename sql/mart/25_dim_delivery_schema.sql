CREATE TABLE IF NOT EXISTS mart.dim_delivery_schema (
    delivery_schema TEXT PRIMARY KEY,
    schema_name TEXT NOT NULL,
    sort_order INTEGER NOT NULL
);

TRUNCATE TABLE mart.dim_delivery_schema;

INSERT INTO mart.dim_delivery_schema (delivery_schema, schema_name, sort_order)
VALUES
    ('FBO', 'FBO (со склада площадки)', 1),
    ('FBS', 'FBS (со склада продавца)', 2);
