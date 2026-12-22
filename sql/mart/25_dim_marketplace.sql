CREATE TABLE IF NOT EXISTS mart.dim_marketplace (
    marketplace TEXT PRIMARY KEY,
    marketplace_name TEXT NOT NULL,
    sort_order INTEGER NOT NULL
);

TRUNCATE TABLE mart.dim_marketplace;

INSERT INTO mart.dim_marketplace (marketplace, marketplace_name, sort_order)
VALUES
    ('WB', 'Wildberries', 1),
    ('Ozon', 'Ozon', 2);
