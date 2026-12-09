-- Создаём схему витрин, если её ещё нет.
CREATE SCHEMA IF NOT EXISTS mart;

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
