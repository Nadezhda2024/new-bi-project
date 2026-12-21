CREATE TABLE IF NOT EXISTS mart.dim_date (
    date_id DATE PRIMARY KEY,
    year INTEGER NOT NULL,
    quarter INTEGER NOT NULL,
    month INTEGER NOT NULL,
    month_name TEXT NOT NULL,
    week_of_year INTEGER NOT NULL,
    day_of_week INTEGER NOT NULL,
    day_name TEXT NOT NULL,
    is_weekend BOOLEAN NOT NULL
);

WITH source_dates AS (
    SELECT date::DATE AS date_id FROM core.fct_orders
    UNION ALL SELECT date::DATE FROM core.fct_sales
    UNION ALL SELECT snapshot_date FROM core.fct_stocks
    UNION ALL SELECT date_from FROM core.fct_financial_reports
    UNION ALL SELECT date_to FROM core.fct_financial_reports
    UNION ALL
    SELECT COALESCE(
        NULLIF(BTRIM(sale_date), '')::DATE,
        NULLIF(BTRIM(rr_dt), '')::DATE,
        NULLIF(BTRIM(order_date), '')::DATE
    )
    FROM core.fct_financial_reports
    UNION ALL SELECT period_start FROM core.fct_sales_funnel
    UNION ALL SELECT period_end FROM core.fct_sales_funnel
    UNION ALL SELECT date FROM core.fct_advert_stats
    UNION ALL SELECT date FROM core.fct_advert_positions
    UNION ALL SELECT created_date::DATE FROM core.fct_feedbacks
    UNION ALL SELECT created_date::DATE FROM core.fct_questions
),
bounds AS (
    SELECT
        LEAST(COALESCE(MIN(date_id), DATE '2026-01-01'), DATE '2026-01-01') AS start_date,
        GREATEST(COALESCE(MAX(date_id), DATE '2027-12-31'), DATE '2027-12-31') AS end_date
    FROM source_dates
),
calendar AS (
    SELECT series.day::DATE AS date_id
    FROM bounds
    CROSS JOIN LATERAL GENERATE_SERIES(
        bounds.start_date::TIMESTAMP,
        bounds.end_date::TIMESTAMP,
        INTERVAL '1 day'
    ) AS series(day)
),
labels AS (
    SELECT
        ARRAY['Январь','Февраль','Март','Апрель','Май','Июнь',
              'Июль','Август','Сентябрь','Октябрь','Ноябрь','Декабрь'] AS months,
        ARRAY['Понедельник','Вторник','Среда','Четверг','Пятница','Суббота','Воскресенье'] AS weekdays
)
INSERT INTO mart.dim_date (
    date_id, year, quarter, month, month_name, week_of_year,
    day_of_week, day_name, is_weekend
)
SELECT
    calendar.date_id,
    EXTRACT(YEAR FROM calendar.date_id)::INTEGER,
    EXTRACT(QUARTER FROM calendar.date_id)::INTEGER,
    EXTRACT(MONTH FROM calendar.date_id)::INTEGER,
    labels.months[EXTRACT(MONTH FROM calendar.date_id)::INTEGER],
    EXTRACT(WEEK FROM calendar.date_id)::INTEGER,
    EXTRACT(ISODOW FROM calendar.date_id)::INTEGER,
    labels.weekdays[EXTRACT(ISODOW FROM calendar.date_id)::INTEGER],
    EXTRACT(ISODOW FROM calendar.date_id)::INTEGER IN (6, 7)
FROM calendar
CROSS JOIN labels
ON CONFLICT (date_id) DO NOTHING;

DO $$
BEGIN
    IF to_regclass('core.ozon_fct_orders') IS NOT NULL
       AND to_regclass('core.ozon_fct_stocks') IS NOT NULL
       AND to_regclass('core.ozon_fct_financial_reports') IS NOT NULL
       AND to_regclass('core.ozon_fct_advert_stats') IS NOT NULL
       AND to_regclass('core.ozon_dim_adverts') IS NOT NULL
    THEN
        EXECUTE $ozon_dates$
        WITH source_dates AS (
            SELECT created_at::DATE AS date_id
            FROM core.ozon_fct_orders
            WHERE created_at IS NOT NULL
            UNION ALL
            SELECT snapshot_date FROM core.ozon_fct_stocks
            UNION ALL
            SELECT accrual_date FROM core.ozon_fct_financial_reports
            UNION ALL
            SELECT stat_date FROM core.ozon_fct_advert_stats
            UNION ALL
            SELECT from_date FROM core.ozon_dim_adverts
            UNION ALL
            SELECT to_date FROM core.ozon_dim_adverts
        ),
        bounds AS (
            SELECT
                LEAST(
                    COALESCE(MIN(date_id), DATE '2026-01-01'),
                    DATE '2026-01-01'
                ) AS start_date,
                GREATEST(
                    COALESCE(MAX(date_id), DATE '2027-12-31'),
                    DATE '2027-12-31'
                ) AS end_date
            FROM source_dates
        ),
        calendar AS (
            SELECT series.day::DATE AS date_id
            FROM bounds
            CROSS JOIN LATERAL GENERATE_SERIES(
                bounds.start_date::TIMESTAMP,
                bounds.end_date::TIMESTAMP,
                INTERVAL '1 day'
            ) AS series(day)
        ),
        labels AS (
            SELECT
                ARRAY[
                    'Январь','Февраль','Март','Апрель','Май','Июнь',
                    'Июль','Август','Сентябрь','Октябрь','Ноябрь','Декабрь'
                ] AS months,
                ARRAY[
                    'Понедельник','Вторник','Среда','Четверг',
                    'Пятница','Суббота','Воскресенье'
                ] AS weekdays
        )
        INSERT INTO mart.dim_date (
            date_id, year, quarter, month, month_name, week_of_year,
            day_of_week, day_name, is_weekend
        )
        SELECT
            calendar.date_id,
            EXTRACT(YEAR FROM calendar.date_id)::INTEGER,
            EXTRACT(QUARTER FROM calendar.date_id)::INTEGER,
            EXTRACT(MONTH FROM calendar.date_id)::INTEGER,
            labels.months[EXTRACT(MONTH FROM calendar.date_id)::INTEGER],
            EXTRACT(WEEK FROM calendar.date_id)::INTEGER,
            EXTRACT(ISODOW FROM calendar.date_id)::INTEGER,
            labels.weekdays[EXTRACT(ISODOW FROM calendar.date_id)::INTEGER],
            EXTRACT(ISODOW FROM calendar.date_id)::INTEGER IN (6, 7)
        FROM calendar
        CROSS JOIN labels
        ON CONFLICT (date_id) DO NOTHING
        $ozon_dates$;
    END IF;
END
$$;
