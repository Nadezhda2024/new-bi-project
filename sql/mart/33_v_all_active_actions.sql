CREATE OR REPLACE VIEW mart.v_all_active_actions AS
SELECT
    'Ozon'::TEXT AS marketplace,
    sku::TEXT AS item_key,
    action_title AS action_name,
    action_price,
    is_in_action
FROM mart.ozon_dim_active_actions

UNION ALL

SELECT
    'WB'::TEXT AS marketplace,
    nm_id::TEXT AS item_key,
    promo_name AS action_name,
    NULL::NUMERIC AS action_price,
    in_action AS is_in_action
FROM mart.wb_dim_active_actions;
