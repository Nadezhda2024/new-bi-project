import argparse

from db_init import CORE_SQL_FILES as BASE_CORE_SQL_FILES, init_db


CORE_SQL_FILES = [
    *BASE_CORE_SQL_FILES,
    "14_fct_stock_history_daily.sql",
    "15_fct_stock_history_metrics.sql",
]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Инициализация слоёв DWH.")
    parser.add_argument(
        "--mart-only",
        action="store_true",
        help="Пересобрать только mart, не запуская SQL core.",
    )
    init_db(
        mart_only=parser.parse_args().mart_only,
        core_sql_files=CORE_SQL_FILES,
    )
