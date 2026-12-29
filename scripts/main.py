import argparse
import logging
import os
import sys


ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if ROOT_DIR in sys.path:
    sys.path.remove(ROOT_DIR)
sys.path.insert(0, ROOT_DIR)

from main import run_pipeline_optimized_test
from scripts.db_init import init_db
from scripts.db_loader import (
    load_ozon_to_staging,
    load_wb_actions_and_incomes_to_staging,
)


def run_wb_pipeline():
    try:
        run_pipeline_optimized_test()
    except Exception as exc:
        logging.warning("Ошибка загрузки основного пайплайна WB: %s", exc)

    if os.getenv("WB_LOAD_ACTIONS_AND_INCOMES", "false").lower() == "true":
        try:
            load_wb_actions_and_incomes_to_staging()
        except Exception as exc:
            logging.warning(
                "Пропущена загрузка WB actions/incomes из-за ошибки доступа: %s",
                exc,
            )

    init_db(wb_only=True)


def run_ozon_pipeline():
    load_ozon_to_staging()
    init_db(ozon_only=True)


def parse_args():
    parser = argparse.ArgumentParser(description="Запуск пайплайнов маркетплейсов")
    scope = parser.add_mutually_exclusive_group()
    scope.add_argument(
        "--wb-only",
        action="store_true",
        help="Запустить только Wildberries",
    )
    scope.add_argument(
        "--ozon-only",
        action="store_true",
        help="Запустить только Ozon",
    )
    return parser.parse_args()


def main():
    args = parse_args()
    run_wb = not args.ozon_only
    run_ozon = not args.wb_only

    if run_wb:
        try:
            run_wb_pipeline()
        except Exception as exc:
            print(f"Ошибка пайплайна Wildberries: {exc}", file=sys.stderr)

    if run_ozon:
        try:
            run_ozon_pipeline()
        except Exception as exc:
            print(f"Ошибка пайплайна Ozon: {exc}", file=sys.stderr)


if __name__ == "__main__":
    main()
