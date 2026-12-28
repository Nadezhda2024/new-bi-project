DROP TABLE IF EXISTS mart.ozon_dim_adverts CASCADE;

CREATE TABLE mart.ozon_dim_adverts (
    campaign_id BIGINT PRIMARY KEY,
    title TEXT,
    state TEXT,
    adv_object_type TEXT,
    payment_type TEXT,
    from_date DATE,
    to_date DATE,
    daily_budget NUMERIC(16, 2),
    budget NUMERIC(16, 2)
);

INSERT INTO mart.ozon_dim_adverts (
    campaign_id, title, state, adv_object_type, payment_type,
    from_date, to_date, daily_budget, budget
)
SELECT
    campaign_id,
    title,
    state,
    adv_object_type,
    payment_type,
    from_date,
    to_date,
    daily_budget,
    budget
FROM core.ozon_dim_adverts;

INSERT INTO mart.ozon_dim_adverts (
    campaign_id, title, state, adv_object_type, payment_type,
    from_date, to_date, daily_budget, budget
)
VALUES (
    0,
    'Реклама Ozon (общий расход без SKU)',
    'ACTIVE',
    'OTHER',
    'OTHER',
    NULL,
    NULL,
    0,
    0
)
ON CONFLICT (campaign_id) DO UPDATE
SET title = EXCLUDED.title;

INSERT INTO mart.ozon_dim_adverts (
    campaign_id, title, state, adv_object_type, payment_type,
    from_date, to_date, daily_budget, budget
)
VALUES
    (-74, 'Ozon: Звёздные товары (бустинг)', 'ACTIVE', 'STARS', 'OTHER', NULL, NULL, 0, 0),
    (-54, 'Ozon: Продвижение товара (начисления)', 'ACTIVE', 'PROMOTION', 'OTHER', NULL, NULL, 0, 0),
    (-3, 'Ozon: Продвижение бренда (начисления)', 'ACTIVE', 'BRAND', 'OTHER', NULL, NULL, 0, 0),
    (-130, 'Ozon: Медийная реклама (начисления)', 'ACTIVE', 'DISPLAY', 'OTHER', NULL, NULL, 0, 0),
    (-19, 'Ozon: Внешняя реклама и соцсети (начисления)', 'ACTIVE', 'EXTERNAL', 'OTHER', NULL, NULL, 0, 0)
ON CONFLICT (campaign_id) DO UPDATE
SET title = EXCLUDED.title;
