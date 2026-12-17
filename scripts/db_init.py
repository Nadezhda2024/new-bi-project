import argparse
import os
from pathlib import Path

import psycopg2
from dotenv import load_dotenv

BASE_DIR = Path(__file__).resolve().parent.parent
load_dotenv(dotenv_path=BASE_DIR / "scripts" / ".env")

CORE_SQL_FILES = [
    "00_init_core_schema.sql",
    "01_dim_cards.sql",
    "02_dim_sku.sql",
    "03_dim_cost_prices.sql",
    "04_dim_adverts.sql",
    "05_fct_orders.sql",
    "06_fct_sales.sql",
    "07_fct_stocks.sql",
    "08_fct_financial_reports.sql",
    "09_fct_feedbacks.sql",
    "10_fct_questions.sql",
    "11_fct_sales_funnel.sql",
    "12_fct_advert_stats.sql",
    "13_fct_advert_positions.sql",
]
MART_SQL_FILES = [
    "00_init_mart_schema.sql",
    "01_dim_date.sql",
    "02_dim_times.sql",
    "03_dim_warehouses.sql",
    "04_dim_cards.sql",
    "05_dim_sku.sql",
    "06_dim_adverts.sql",
    "07_fct_sales_pnl_daily_sku.sql",
    "08_fct_orders_daily_sku.sql",
    "09_fct_stocks_daily_sku.sql",
    "10_fct_funnel_cards.sql",
    "11_fct_advert_daily_cards.sql",
    "12_fct_feedbacks_daily_cards.sql",
]


def init_db(mart_only=False, core_sql_files=None):
    sql_paths = []
    if not mart_only:
        selected_core_sql_files = core_sql_files or CORE_SQL_FILES
        sql_paths.extend(
            (BASE_DIR / "sql" / "core" / name, "core")
            for name in selected_core_sql_files
        )
    sql_paths.extend(
        (BASE_DIR / "sql" / "mart" / name, "mart") for name in MART_SQL_FILES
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
            for sql_path, schema in sql_paths:
                cursor.execute(sql_path.read_text(encoding="utf-8"))
                print(f"SQL-скрипт {schema}/{sql_path.name} успешно выполнен.")

        conn.commit()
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
    init_db(mart_only=parser.parse_args().mart_only)
