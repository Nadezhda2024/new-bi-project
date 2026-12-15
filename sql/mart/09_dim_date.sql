CREATE TABLE IF NOT EXISTS mart.dim_date (
    date DATE PRIMARY KEY,
    date_id INTEGER NOT NULL,
    date_index INTEGER NOT NULL,
    date_rus TEXT NOT NULL,
    date_rus_short TEXT NOT NULL,
    day_month TEXT NOT NULL,
    day_of_month INTEGER NOT NULL,
    weekday_number INTEGER NOT NULL,
    weekday_short TEXT NOT NULL,
    weekday_full TEXT NOT NULL,
    week_number INTEGER NOT NULL,
    week_start DATE NOT NULL,
    week_end DATE NOT NULL,
    weeks_period TEXT NOT NULL,
    weeks_period_short TEXT NOT NULL,
    year_week TEXT NOT NULL,
    sort_year_week INTEGER NOT NULL,
    period_index INTEGER NOT NULL,
    month_number INTEGER NOT NULL,
    month_short TEXT NOT NULL,
    month_full TEXT NOT NULL,
    quarter_number INTEGER NOT NULL,
    quarter_name TEXT NOT NULL,
    year INTEGER NOT NULL,
    year_month TEXT NOT NULL,
    month_year TEXT NOT NULL,
    month_year_full TEXT NOT NULL,
    sort_year_month INTEGER NOT NULL,
    sort_year_quarter INTEGER NOT NULL,
    is_weekend INTEGER NOT NULL,
    is_holiday INTEGER NOT NULL,
    is_less_today BOOLEAN NOT NULL
);

TRUNCATE TABLE mart.dim_date;

WITH labels AS (
    SELECT
        ARRAY['января','февраля','марта','апреля','мая','июня',
              'июля','августа','сентября','октября','ноября','декабря'] AS month_genitive,
        ARRAY['янв','фев','мар','апр','май','июн',
              'июл','авг','сен','окт','ноя','дек'] AS month_short,
        ARRAY['Январь','Февраль','Март','Апрель','Май','Июнь',
              'Июль','Август','Сентябрь','Октябрь','Ноябрь','Декабрь'] AS month_full,
        ARRAY['Пн','Вт','Ср','Чт','Пт','Сб','Вс'] AS weekday_short,
        ARRAY['Понедельник','Вторник','Среда','Четверг','Пятница','Суббота','Воскресенье'] AS weekday_full
),
dates AS (
    SELECT
        d::DATE AS date,
        d::DATE - DATE '2025-01-01' + 1 AS date_index
    FROM GENERATE_SERIES(
        TIMESTAMP '2025-01-01',
        TIMESTAMP '2027-12-31',
        INTERVAL '1 day'
    ) AS d
),
calendar AS (
    SELECT
        date,
        date_index,
        EXTRACT(DAY FROM date)::INTEGER AS day_of_month,
        EXTRACT(ISODOW FROM date)::INTEGER AS weekday_number,
        EXTRACT(ISOYEAR FROM date)::INTEGER AS iso_year,
        EXTRACT(WEEK FROM date)::INTEGER AS week_number,
        (date - (EXTRACT(ISODOW FROM date)::INTEGER - 1))::DATE AS week_start,
        (date + (7 - EXTRACT(ISODOW FROM date)::INTEGER))::DATE AS week_end,
        EXTRACT(MONTH FROM date)::INTEGER AS month_number,
        EXTRACT(YEAR FROM date)::INTEGER AS year,
        EXTRACT(QUARTER FROM date)::INTEGER AS quarter_number
    FROM dates
)
INSERT INTO mart.dim_date (
    date, date_id, date_index, date_rus, date_rus_short, day_month,
    day_of_month, weekday_number, weekday_short, weekday_full,
    week_number, week_start, week_end, weeks_period, weeks_period_short,
    year_week, sort_year_week, period_index, month_number, month_short,
    month_full, quarter_number, quarter_name, year, year_month,
    month_year, month_year_full, sort_year_month, sort_year_quarter,
    is_weekend, is_holiday, is_less_today
)
SELECT
    c.date,
    TO_CHAR(c.date, 'YYYYMMDD')::INTEGER,
    c.date_index::INTEGER,
    c.day_of_month::TEXT || ' ' || l.month_genitive[c.month_number]
        || ' ' || c.year::TEXT,
    TO_CHAR(c.date, 'DD.MM.YYYY'),
    c.day_of_month::TEXT || ' ' || l.month_short[c.month_number],
    c.day_of_month,
    c.weekday_number,
    l.weekday_short[c.weekday_number],
    l.weekday_full[c.weekday_number],
    c.week_number,
    c.week_start,
    c.week_end,
    TO_CHAR(c.week_start, 'DD.MM.YYYY') || ' - ' || TO_CHAR(c.week_end, 'DD.MM.YYYY'),
    TO_CHAR(c.week_start, 'DD.MM') || ' - ' || TO_CHAR(c.week_end, 'DD.MM'),
    c.iso_year::TEXT || '-' || LPAD(c.week_number::TEXT, 2, '0'),
    c.iso_year * 100 + c.week_number,
    (c.year - 2025) * 12 + c.month_number,
    c.month_number,
    l.month_short[c.month_number],
    l.month_full[c.month_number],
    c.quarter_number,
    'Кв ' || c.quarter_number::TEXT,
    c.year,
    c.year::TEXT || '-' || LPAD(c.month_number::TEXT, 2, '0'),
    l.month_short[c.month_number] || ' ' || c.year::TEXT,
    l.month_full[c.month_number] || ' ' || c.year::TEXT,
    c.year * 100 + c.month_number,
    c.year * 10 + c.quarter_number,
    CASE WHEN c.weekday_number IN (6, 7) THEN 1 ELSE 0 END,
    CASE
        WHEN (c.month_number = 1 AND c.day_of_month BETWEEN 1 AND 8)
          OR (c.month_number = 2 AND c.day_of_month = 23)
          OR (c.month_number = 3 AND c.day_of_month = 8)
          OR (c.month_number = 5 AND c.day_of_month IN (1, 9))
          OR (c.month_number = 6 AND c.day_of_month = 12)
          OR (c.month_number = 11 AND c.day_of_month = 4)
        THEN 1 ELSE 0
    END,
    c.date < CURRENT_DATE
FROM calendar AS c
CROSS JOIN labels AS l;

COMMENT ON TABLE mart.dim_date IS
    'Единый календарь витринного слоя за период с 2025-01-01 по 2027-12-31.';
COMMENT ON COLUMN mart.dim_date.date IS 'Календарная дата.';
COMMENT ON COLUMN mart.dim_date.date_id IS 'Числовой идентификатор даты в формате YYYYMMDD.';
COMMENT ON COLUMN mart.dim_date.is_holiday IS
    '1 для официальных государственных праздников РФ без переносов выходных.';

ALTER TABLE mart.dim_date OWNER TO wb_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE mart.dim_date TO wb_user;
