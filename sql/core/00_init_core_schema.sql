-- Создаём схему core, если её ещё нет.
CREATE SCHEMA IF NOT EXISTS core;

-- Удаляем устаревшие справочники до пересборки новой модели core.
DROP TABLE IF EXISTS core.dim_products CASCADE;
DROP TABLE IF EXISTS core.dim_content_cards CASCADE;

-- Разрешаем пользователю работать со схемой и создавать в ней объекты.
GRANT USAGE, CREATE ON SCHEMA core TO wb_user;

-- Выдаём права на существующие таблицы.
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA core TO wb_user;

-- Выдаём права на существующие последовательности.
GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA core TO wb_user;

-- Права для будущих таблиц, создаваемых текущим пользователем.
ALTER DEFAULT PRIVILEGES IN SCHEMA core
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO wb_user;

-- Права для будущих последовательностей, создаваемых текущим пользователем.
ALTER DEFAULT PRIVILEGES IN SCHEMA core
GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO wb_user;
