CREATE OR REPLACE VIEW mart.v_all_advert_daily AS
SELECT
    'WB'::TEXT AS marketplace,
    f.date AS stat_date,
    f.advert_id AS campaign_id,
    COALESCE(NULLIF(BTRIM(da.advert_name), ''), 'Кампания WB ' || f.advert_id::TEXT) AS campaign_name,
    CASE
        WHEN f.advert_id = -1 THEN 'WB: ВБ.Продвижение (финотчёт)'
        WHEN da.advert_type = 9 AND LOWER(COALESCE(da.bid_type, '')) = 'manual' THEN 'WB: Ручная ставка / Поиск и полки'
        WHEN da.advert_type = 9 THEN 'WB: Единая ставка / Аукцион (CPM/CPC)'
        WHEN da.advert_type = 8 THEN 'WB: Автореклама (архив)'
        WHEN da.advert_type IN (4,5,6,7) THEN 'WB: Поиск / Каталог / Карточка (архив)'
        ELSE 'WB: Прочее продвижение (' || COALESCE(da.advert_type::TEXT, '0') || ')'
    END AS promo_type,
    nm_id::TEXT AS item_key,
    views,
    clicks,
    ad_spend,
    total_attributed_orders AS ad_orders,
    ad_orders_sum
FROM mart.fct_advert_daily_cards f
LEFT JOIN mart.dim_adverts da
    ON da.advert_id = f.advert_id

UNION ALL

SELECT
    'Ozon'::TEXT AS marketplace,
    f.stat_date,
    f.campaign_id,
    CASE
        WHEN f.campaign_id = 0 THEN 'Ozon: Оплата за заказ (начисления)'
        ELSE COALESCE(NULLIF(BTRIM(oda.title), ''), 'Кампания Ozon ' || f.campaign_id::TEXT)
    END AS campaign_name,
    CASE
        WHEN f.campaign_id = 0 OR UPPER(COALESCE(oda.adv_object_type, '')) = 'SEARCH_PROMO' OR UPPER(COALESCE(oda.payment_type, '')) = 'CPO' THEN 'Ozon: Оплата за заказ (CPO)'
        WHEN f.campaign_id = -74 THEN 'Ozon: Звёздные товары (бустинг)'
        WHEN f.campaign_id = -54 THEN 'Ozon: Продвижение товара (начисления)'
        WHEN f.campaign_id = -3 OR UPPER(COALESCE(oda.adv_object_type, '')) = 'BRAND_SHELF' THEN 'Ozon: Продвижение бренда'
        WHEN f.campaign_id = -130 OR UPPER(COALESCE(oda.adv_object_type, '')) IN ('BANNER','VIDEO_BANNER','GLOBAL_PROMO') THEN 'Ozon: Медийная реклама'
        WHEN f.campaign_id = -19 OR UPPER(COALESCE(oda.adv_object_type, '')) IN ('REF_VK','REF_BLOGGER') THEN 'Ozon: Внешний трафик и соцсети'
        WHEN UPPER(COALESCE(oda.adv_object_type, '')) = 'SKU' AND UPPER(COALESCE(oda.payment_type, '')) = 'CPM' THEN 'Ozon: Трафареты за показы (CPM)'
        WHEN UPPER(COALESCE(oda.adv_object_type, '')) = 'SKU' THEN 'Ozon: Оплата за клик (Трафареты / Поиск)'
        ELSE 'Ozon: Прочее продвижение (' || COALESCE(oda.adv_object_type, 'OTHER') || ')'
    END AS promo_type,
    sku::TEXT AS item_key,
    views,
    clicks,
    ad_spend,
    orders AS ad_orders,
    ad_orders_sum
FROM mart.ozon_fct_advert_daily_cards f
LEFT JOIN mart.ozon_dim_adverts oda
    ON oda.campaign_id = f.campaign_id;
