DROP TABLE IF EXISTS mart.wb_dim_active_actions CASCADE;

CREATE TABLE mart.wb_dim_active_actions (
    nm_id BIGINT NOT NULL,
    promo_id BIGINT NOT NULL,
    promo_name TEXT,
    in_action BOOLEAN NOT NULL,
    PRIMARY KEY (nm_id, promo_id)
);

INSERT INTO mart.wb_dim_active_actions (
    nm_id,
    promo_id,
    promo_name,
    in_action
)
SELECT
    item.nm_id,
    item.promo_id,
    COALESCE(item.promo_name, promotion.promo_name),
    item.in_action
FROM staging.wb_promotion_items AS item
LEFT JOIN staging.wb_promotions AS promotion
    ON promotion.promo_id = item.promo_id
WHERE item.in_action;
