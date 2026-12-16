-- Создаём схему витрин, если её ещё нет.
CREATE SCHEMA IF NOT EXISTS mart;

DROP TABLE IF EXISTS mart.pnl_summary CASCADE;
DROP TABLE IF EXISTS mart.unit_economics_sku CASCADE;
DROP TABLE IF EXISTS mart.sales_dynamics_daily CASCADE;
DROP TABLE IF EXISTS mart.stocks_and_turnover CASCADE;
DROP TABLE IF EXISTS mart.content_and_feedback_analysis CASCADE;
DROP TABLE IF EXISTS mart.dim_content_seo CASCADE;
DROP TABLE IF EXISTS mart.fct_orders CASCADE;

-- Передаём владение схемой пользователю wb_user.
ALTER SCHEMA mart OWNER TO wb_user;

-- Выдаём пользователю все права на схему и существующие объекты.
GRANT ALL PRIVILEGES ON SCHEMA mart TO wb_user;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA mart TO wb_user;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA mart TO wb_user;

-- Выдаём все права на будущие таблицы и последовательности.
ALTER DEFAULT PRIVILEGES IN SCHEMA mart
GRANT ALL PRIVILEGES ON TABLES TO wb_user;

ALTER DEFAULT PRIVILEGES IN SCHEMA mart
GRANT ALL PRIVILEGES ON SEQUENCES TO wb_user;
