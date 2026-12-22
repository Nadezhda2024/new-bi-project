import argparse
import os
from pathlib import Path

import psycopg2
from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(dotenv_path=BASE_DIR / "scripts" / ".env")

CORE_BASE_SQL_FILES = {"00_init_core_schema.sql"}
MART_BASE_SQL_FILES = {
    "00_init_mart_schema.sql",
    "01_dim_date.sql",
    "02_dim_times.sql",
}
MART_COMMON_SQL_FILES = {
    "24_v_all_funnel_daily.sql",
    "25_dim_marketplace.sql",
    "26_dim_delivery_schema.sql",
    "27_dim_items.sql",
    "28_v_all_orders_hourly.sql",
}


def _sorted_sql_files(directory):
    return sorted(directory.glob("*.sql"), key=lambda path: path.name)


def _select_sql_files(directory, base_files, ozon_only, wb_only):
    selected = [
        path
        for path in _sorted_sql_files(directory)
        if path.name in base_files
    ]
    for path in _sorted_sql_files(directory):
        if path.name in base_files:
            continue
        if path.name in MART_COMMON_SQL_FILES or "v_all_" in path.name:
            selected.append(path)
        elif ozon_only and "ozon" in path.name:
            selected.append(path)
        elif wb_only and "ozon" not in path.name:
            selected.append(path)
        elif not ozon_only and not wb_only:
            selected.append(path)
    return sorted(selected, key=lambda path: path.name)


def init_db(
    mart_only=False,
    core_sql_files=None,
    staging_only=False,
    ozon_only=False,
    wb_only=False,
):
    sql_paths = []
    if staging_only:
        staging_dirs = []
        if not ozon_only:
            staging_dirs.append(BASE_DIR / "sql" / "staging" / "wb")
        if not wb_only:
            staging_dirs.append(BASE_DIR / "sql" / "staging" / "ozon")
        sql_paths.extend(
            (path, f"staging/{path.parent.name}")
            for directory in staging_dirs
            for path in sorted(directory.glob("*.sql"))
        )
    else:
        if not mart_only:
            core_directory = BASE_DIR / "sql" / "core"
            if core_sql_files is not None:
                selected_core_sql_files = [
                    core_directory / name for name in core_sql_files
                ]
            else:
                selected_core_sql_files = _select_sql_files(
                    core_directory,
                    CORE_BASE_SQL_FILES,
                    ozon_only,
                    wb_only,
                )
            sql_paths.extend(
                (path, "core") for path in selected_core_sql_files
            )
        mart_directory = BASE_DIR / "sql" / "mart"
        selected_mart_sql_files = _select_sql_files(
            mart_directory,
            MART_BASE_SQL_FILES,
            ozon_only,
            wb_only,
        )
        sql_paths.extend(
            (path, "mart") for path in selected_mart_sql_files
        )
    missing_files = [
        str(path) for path, _schema in sql_paths if not path.is_file()
    ]
    if missing_files:
        raise FileNotFoundError(
            "SQL-файлы не найдены: " + ", ".join(missing_files)
        )

    conn = None
    try:
        conn = psycopg2.connect(
            dbname=os.getenv("DB_NAME", "wb_analytics"),
            user=os.getenv("DB_USER"),
            password=os.getenv("DB_PASSWORD"),
            host=os.getenv("DB_HOST", "localhost"),
            port=os.getenv("DB_PORT", "5432"),
        )
        with conn.cursor() as cursor:
            if staging_only:
                cursor.execute("CREATE SCHEMA IF NOT EXISTS staging")
            for sql_path, schema in sql_paths:
                cursor.execute(sql_path.read_text(encoding="utf-8"))
                print(f"SQL-скрипт {schema}/{sql_path.name} успешно выполнен.")

        conn.commit()
        if staging_only:
            print("Инициализация staging-таблиц завершена.")
        else:
            print(
                "Пересборка слоя mart завершена."
                if mart_only
                else "Пересборка слоёв core и mart завершена."
            )
    except Exception:
        if conn is not None:
            conn.rollback()
        raise
    finally:
        if conn is not None:
            conn.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Инициализация слоёв DWH.")
    parser.add_argument(
        "--mart-only",
        action="store_true",
        help="Пересобрать только mart, не запуская SQL core.",
    )
    parser.add_argument(
        "--staging-only",
        action="store_true",
        help="Создать только staging-таблицы.",
    )
    parser.add_argument(
        "--ozon-only",
        action="store_true",
        help="Пересобрать только контур Ozon.",
    )
    parser.add_argument(
        "--wb-only",
        action="store_true",
        help="Пересобрать только контур Wildberries.",
    )
    args = parser.parse_args()
    if args.ozon_only and args.wb_only:
        parser.error("--ozon-only и --wb-only нельзя использовать одновременно")
    init_db(
        mart_only=args.mart_only,
        staging_only=args.staging_only,
        ozon_only=args.ozon_only,
        wb_only=args.wb_only,
    )
