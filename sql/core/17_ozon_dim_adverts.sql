DROP TABLE IF EXISTS core.ozon_dim_adverts CASCADE;

CREATE TABLE core.ozon_dim_adverts (
    campaign_id BIGINT PRIMARY KEY,
    title TEXT,
    state TEXT,
    adv_object_type TEXT,
    payment_type TEXT,
    from_date DATE,
    to_date DATE,
    daily_budget NUMERIC(16, 2),
    budget NUMERIC(16, 2),
    created_at TIMESTAMPTZ,
    updated_at TIMESTAMPTZ
);

INSERT INTO core.ozon_dim_adverts (
    campaign_id, title, state, adv_object_type, payment_type,
    from_date, to_date, daily_budget, budget, created_at, updated_at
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
    budget,
    created_at,
    updated_at
FROM staging.ozon_advert_campaigns
WHERE campaign_id IS NOT NULL;
