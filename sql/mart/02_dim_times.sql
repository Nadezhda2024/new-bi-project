DROP TABLE IF EXISTS mart.dim_times CASCADE;

CREATE TABLE mart.dim_times (
    hour_id INTEGER PRIMARY KEY,
    time_bucket TEXT NOT NULL,
    is_peak_hour BOOLEAN NOT NULL,
    CHECK (hour_id BETWEEN 0 AND 23)
);

TRUNCATE TABLE mart.dim_times CASCADE;

INSERT INTO mart.dim_times (hour_id, time_bucket, is_peak_hour)
SELECT
    hour_id,
    CASE
        WHEN hour_id BETWEEN 0 AND 5 THEN 'Ночь'
        WHEN hour_id BETWEEN 6 AND 11 THEN 'Утро'
        WHEN hour_id BETWEEN 12 AND 17 THEN 'День'
        ELSE 'Вечер'
    END,
    hour_id = ANY (ARRAY[9, 10, 11, 18, 19, 20])
FROM GENERATE_SERIES(0, 23) AS hour_id;
