DROP TABLE IF EXISTS core.fct_incomes CASCADE;

CREATE TABLE core.fct_incomes (
    income_id BIGINT NOT NULL,
    income_date TIMESTAMPTZ,
    last_change_date TIMESTAMPTZ,
    barcode TEXT NOT NULL,
    nm_id BIGINT NOT NULL,
    quantity INTEGER,
    warehouse_name TEXT,
    status TEXT,
    PRIMARY KEY (income_id, barcode, nm_id)
);

INSERT INTO core.fct_incomes (
    income_id,
    income_date,
    last_change_date,
    barcode,
    nm_id,
    quantity,
    warehouse_name,
    status
)
SELECT
    income_id,
    income_date,
    last_change_date,
    barcode,
    nm_id,
    quantity,
    warehouse_name,
    status
FROM staging.wb_incomes;
