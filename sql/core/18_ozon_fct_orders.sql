DROP TABLE IF EXISTS core.ozon_fct_orders CASCADE;

CREATE TABLE core.ozon_fct_orders (
    delivery_schema TEXT NOT NULL,
    posting_number TEXT NOT NULL,
    order_id BIGINT,
    status TEXT,
    created_at TIMESTAMPTZ,
    in_process_at TIMESTAMPTZ,
    sku BIGINT NOT NULL,
    offer_id TEXT,
    name TEXT,
    quantity INTEGER NOT NULL,
    price NUMERIC(16, 2),
    payout NUMERIC(16, 2),
    commission_amount NUMERIC(16, 2),
    warehouse_id BIGINT,
    warehouse_name TEXT,
    cluster_from TEXT,
    cluster_to TEXT,
    PRIMARY KEY (delivery_schema, posting_number, sku)
);

WITH orders AS (
    SELECT
        'FBO'::TEXT AS delivery_schema,
        posting_number,
        order_id,
        status,
        created_at,
        in_process_at,
        sku,
        offer_id,
        name,
        quantity,
        price,
        payout,
        commission_amount,
        warehouse_id,
        warehouse_name,
        cluster_from,
        cluster_to
    FROM staging.ozon_postings_fbo
    WHERE posting_number IS NOT NULL
      AND sku IS NOT NULL
      AND quantity IS NOT NULL

    UNION ALL

    SELECT
        'FBS'::TEXT AS delivery_schema,
        posting_number,
        order_id,
        status,
        created_at,
        in_process_at,
        sku,
        offer_id,
        name,
        quantity,
        price,
        payout,
        commission_amount,
        warehouse_id,
        warehouse_name,
        cluster_from,
        cluster_to
    FROM staging.ozon_postings_fbs
    WHERE posting_number IS NOT NULL
      AND sku IS NOT NULL
      AND quantity IS NOT NULL
)
INSERT INTO core.ozon_fct_orders (
    delivery_schema, posting_number, order_id, status, created_at,
    in_process_at, sku, offer_id, name, quantity, price, payout,
    commission_amount, warehouse_id, warehouse_name, cluster_from, cluster_to
)
SELECT
    delivery_schema,
    posting_number,
    order_id,
    status,
    created_at,
    in_process_at,
    sku,
    offer_id,
    name,
    quantity,
    price,
    payout,
    commission_amount,
    warehouse_id,
    warehouse_name,
    cluster_from,
    cluster_to
FROM orders;
