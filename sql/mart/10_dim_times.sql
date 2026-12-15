CREATE TABLE IF NOT EXISTS mart.dim_times (
    time_key TIME PRIMARY KEY,
    hours INTEGER NOT NULL,
    hours_float TEXT NOT NULL
);

TRUNCATE TABLE mart.dim_times;

INSERT INTO mart.dim_times (
    time_key,
    hours,
    hours_float
)
SELECT
    generated_time::TIME AS time_key,
    EXTRACT(HOUR FROM generated_time::TIME)::INTEGER AS hours,
    EXTRACT(HOUR FROM generated_time::TIME)::TEXT
        || ':00 - '
        || EXTRACT(HOUR FROM generated_time::TIME)::TEXT
        || ':59' AS hours_float
FROM generate_series(
    TIMESTAMP '1970-01-01 00:00:00',
    TIMESTAMP '1970-01-01 23:59:59',
    INTERVAL '1 second'
) AS generated_time;

DO $$
DECLARE
    dim_times_rows BIGINT;
BEGIN
    SELECT COUNT(*) INTO dim_times_rows
    FROM mart.dim_times;

    IF dim_times_rows <> 86400 THEN
        RAISE EXCEPTION 'mart.dim_times row count is %, expected 86400',
            dim_times_rows;
    END IF;
END
$$;

COMMENT ON TABLE mart.dim_times IS
    'Справочник времени суток с шагом одна секунда для тепловой карты часовой интервал × день недели.';
COMMENT ON COLUMN mart.dim_times.time_key IS 'Время суток от 00:00:00 до 23:59:59.';
COMMENT ON COLUMN mart.dim_times.hours_float IS 'Часовой интервал в формате <час>:00 - <час>:59.';

ALTER TABLE mart.dim_times OWNER TO wb_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE mart.dim_times TO wb_user;
