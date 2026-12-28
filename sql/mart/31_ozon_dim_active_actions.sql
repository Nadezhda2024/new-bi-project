DROP TABLE IF EXISTS mart.ozon_dim_active_actions CASCADE;

CREATE TABLE mart.ozon_dim_active_actions (
    sku BIGINT NOT NULL,
    action_id TEXT NOT NULL,
    action_title TEXT,
    action_price NUMERIC(16, 2),
    is_in_action BOOLEAN NOT NULL,
    PRIMARY KEY (sku, action_id)
);

INSERT INTO mart.ozon_dim_active_actions (
    sku,
    action_id,
    action_title,
    action_price,
    is_in_action
)
SELECT
    product.sku,
    action.action_id,
    action.action_title,
    product.action_price,
    TRUE
FROM staging.ozon_action_products AS product
JOIN staging.ozon_actions AS action
    ON action.action_id = product.action_id;
