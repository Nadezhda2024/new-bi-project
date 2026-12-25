import base64
import json
import time
import sys
import os
from datetime import date, datetime, timedelta, timezone

# Подключаем наш wb_client из папки scripts
ROOT_DIR = os.path.dirname(os.path.abspath(__file__))
if ROOT_DIR not in sys.path:
    sys.path.append(ROOT_DIR)

from scripts.wb_client import (
    write_json_log,
    fetch_content_products_raw,
    fetch_analytics_wb_stocks_raw,
    fetch_analytics_seller_stocks_raw,
    load_raw_content_cards,
    load_raw_feedbacks,
    load_raw_questions,
    load_raw_sales_funnel_products,
    load_raw_sales_funnel_products_history_stub,
    load_raw_advert_data,
    safe_request,
    WB_TOKEN_ANALYTICS,
    WB_TOKEN_CONTENT,
    WB_TOKEN_STAT,
)
from scripts.db_loader import (
    insert_orders_to_staging,
    insert_products_to_staging,
    insert_sales_to_staging,
    insert_stocks_to_staging,
    load_cost_prices_from_google_sheet,
    load_financial_reports_from_excel,
    load_stock_history_from_excel,
    get_db_connection,
)


def get_min_wb_token_ttl_days():
    now = datetime.now(timezone.utc)
    ttl_days = []

    for token in (WB_TOKEN_STAT, WB_TOKEN_CONTENT, WB_TOKEN_ANALYTICS):
        if not token:
            continue

        payload_b64 = token.split(".")[1]
        payload_b64 += "=" * (-len(payload_b64) % 4)
        payload = json.loads(
            base64.urlsafe_b64decode(payload_b64).decode("utf-8")
        )
        exp_timestamp = payload.get("exp")
        if exp_timestamp:
            exp_datetime = datetime.fromtimestamp(exp_timestamp, tz=timezone.utc)
            ttl_days.append((exp_datetime - now).days)

    return min(ttl_days) if ttl_days else "N/A"


def update_core_layer(pipeline_session_id):
    core_sql_dir = os.path.join(ROOT_DIR, "sql", "core")
    sql_files = sorted(
        file_name
        for file_name in os.listdir(core_sql_dir)
        if file_name.endswith(".sql") and file_name != "00_init_core_schema.sql"
    )
    if not sql_files:
        raise FileNotFoundError(f"В каталоге {core_sql_dir} не найдены SQL-скрипты core")

    conn = get_db_connection()
    try:
        for sql_file in sql_files:
            write_json_log(
                "INFO",
                pipeline_session_id,
                "PIPELINE",
                "CORE_SQL_START",
                message=f"Запуск SQL-скрипта {sql_file}",
            )
            try:
                sql_path = os.path.join(core_sql_dir, sql_file)
                with open(sql_path, "r", encoding="utf-8") as file:
                    sql_script = file.read()

                with conn:
                    with conn.cursor() as cursor:
                        cursor.execute(sql_script)
            except Exception as e:
                write_json_log(
                    "ERROR",
                    pipeline_session_id,
                    "PIPELINE",
                    "CORE_SQL_FAILED",
                    error=str(e),
                    message=f"Ошибка выполнения SQL-скрипта {sql_file}",
                )
                raise

            write_json_log(
                "INFO",
                pipeline_session_id,
                "PIPELINE",
                "CORE_SQL_SUCCESS",
                message=f"SQL-скрипт {sql_file} успешно выполнен",
            )
    finally:
        conn.close()


def update_mart_layer(pipeline_session_id):
    mart_sql_dir = os.path.join(ROOT_DIR, "sql", "mart")
    sql_files = sorted(
        file_name
        for file_name in os.listdir(mart_sql_dir)
        if file_name.endswith(".sql") and file_name != "00_init_mart_schema.sql"
    )
    if not sql_files:
        raise FileNotFoundError(f"В каталоге {mart_sql_dir} не найдены SQL-скрипты mart")
    if "05_dim_sku.sql" not in sql_files:
        raise FileNotFoundError("В каталоге mart отсутствует SQL-скрипт 05_dim_sku.sql")

    conn = get_db_connection()
    try:
        for sql_file in sql_files:
            write_json_log(
                "INFO",
                pipeline_session_id,
                "PIPELINE",
                "MART_SQL_START",
                message=f"Запуск SQL-скрипта {sql_file}",
            )
            try:
                sql_path = os.path.join(mart_sql_dir, sql_file)
                with open(sql_path, "r", encoding="utf-8") as file:
                    sql_script = file.read()

                with conn:
                    with conn.cursor() as cursor:
                        cursor.execute(sql_script)
            except Exception as e:
                write_json_log(
                    "ERROR",
                    pipeline_session_id,
                    "PIPELINE",
                    "MART_SQL_FAILED",
                    error=str(e),
                    message=f"Ошибка выполнения SQL-скрипта {sql_file}",
                )
                raise

            write_json_log(
                "INFO",
                pipeline_session_id,
                "PIPELINE",
                "MART_SQL_SUCCESS",
                message=f"SQL-скрипт {sql_file} успешно выполнен",
            )
    finally:
        conn.close()


def run_pipeline_optimized_test():
    pipeline_session_id = "pipeline-session-test"
    write_json_log("INFO", pipeline_session_id, "PIPELINE", "START", message="Запуск оптимизированного пайплайна")
    start_time = time.time()
    yesterday = date.today() - timedelta(days=1)
    date_from = (yesterday - timedelta(days=13)).isoformat()
    date_to = yesterday.isoformat()
    
    try:
        # 1. Выгрузка каталога товаров (1 запрос)
        write_json_log("INFO", pipeline_session_id, "PIPELINE", "CATALOG_START", message="Выгрузка карточек товаров")
        raw_cards = fetch_content_products_raw()
        insert_products_to_staging(raw_cards)

        # Сырой слой WB API: карточки товаров
        write_json_log("INFO", pipeline_session_id, "PIPELINE", "RAW_CONTENT_CARDS_START", message="Выгрузка сырых карточек товаров")
        try:
            raw_content_cards_count = load_raw_content_cards()
            write_json_log(
                "INFO",
                pipeline_session_id,
                "PIPELINE",
                "RAW_CONTENT_CARDS_SUCCESS",
                message=f"Сырые карточки товаров загружены: {raw_content_cards_count} строк",
            )
        except Exception as e:
            write_json_log(
                "ERROR",
                pipeline_session_id,
                "PIPELINE",
                "RAW_CONTENT_CARDS_FAILED",
                error=str(e),
                message="Ошибка выгрузки сырых карточек товаров",
            )
            raise

        # Сырой слой WB API: отзывы
        write_json_log("INFO", pipeline_session_id, "PIPELINE", "RAW_FEEDBACKS_START", message="Выгрузка сырых отзывов")
        try:
            raw_feedbacks_count = load_raw_feedbacks()
            write_json_log(
                "INFO",
                pipeline_session_id,
                "PIPELINE",
                "RAW_FEEDBACKS_SUCCESS",
                message=f"Сырые отзывы загружены: {raw_feedbacks_count} строк",
            )
        except Exception as e:
            write_json_log(
                "ERROR",
                pipeline_session_id,
                "PIPELINE",
                "RAW_FEEDBACKS_FAILED",
                error=str(e),
                message="Ошибка выгрузки сырых отзывов",
            )
            raise

        # Сырой слой WB API: вопросы
        write_json_log("INFO", pipeline_session_id, "PIPELINE", "RAW_QUESTIONS_START", message="Выгрузка сырых вопросов")
        try:
            raw_questions_count = load_raw_questions()
            write_json_log(
                "INFO",
                pipeline_session_id,
                "PIPELINE",
                "RAW_QUESTIONS_SUCCESS",
                message=f"Сырые вопросы загружены: {raw_questions_count} строк",
            )
        except Exception as e:
            write_json_log(
                "ERROR",
                pipeline_session_id,
                "PIPELINE",
                "RAW_QUESTIONS_FAILED",
                error=str(e),
                message="Ошибка выгрузки сырых вопросов",
            )
            raise
        
        headers_stat = {"Authorization": WB_TOKEN_STAT}
        
        # 2. Выгрузка ЗАКАЗОВ пакетом (1 запрос вместо 6)
        write_json_log("INFO", pipeline_session_id, "PIPELINE", "ORDERS_START", message="Выгрузка заказов единым пакетом")
        url_orders = "https://statistics-api.wildberries.ru/api/v1/supplier/orders"
        resp_orders = safe_request("GET", url_orders, headers=headers_stat, params={"dateFrom": date_from, "flag": 0}, timeout=120)
        raw_orders = resp_orders.json() if isinstance(resp_orders.json(), list) else []
        insert_orders_to_staging(raw_orders)
        
        # Ждем 60 секунд ОДИН раз, чтобы гарантированно очистить окно лимита для следующего метода статистики
        write_json_log("INFO", pipeline_session_id, "PIPELINE", "WAIT_LIMIT", message="Пауза 60 сек для очистки лимита статистики перед продажами")
        time.sleep(60.0)
        
        # 3. Выгрузка ПРОДАЖ пакетом (1 запрос вместо 6)
        write_json_log("INFO", pipeline_session_id, "PIPELINE", "SALES_START", message="Выгрузка продаж единым пакетом")
        url_sales = "https://statistics-api.wildberries.ru/api/v1/supplier/sales"
        resp_sales = safe_request("GET", url_sales, headers=headers_stat, params={"dateFrom": date_from, "flag": 0}, timeout=120)
        raw_sales = resp_sales.json() if isinstance(resp_sales.json(), list) else []
        insert_sales_to_staging(raw_sales)
        
        # 4. Выгрузка остатков и аналитики (FBO + FBS + Тренды v2)
        nm_ids = list(set([card.get("nmID") for card in raw_cards if card.get("nmID")]))
        chrt_ids = []
        for card in raw_cards:
            for size in card.get("sizes", []):
                c_id = size.get("chrtID")
                if c_id:
                    chrt_ids.append(c_id)
        chrt_ids = list(set(chrt_ids))
        
        if not nm_ids:
            write_json_log("WARNING", pipeline_session_id, "PIPELINE", "CATALOG_EMPTY", message="Каталог пуст")
        else:
            # Выгрузка FBO (Склады WB)
            write_json_log("INFO", pipeline_session_id, "PIPELINE", "STOCKS_FBO_START", message="Выгрузка остатков FBO")
            raw_wb = fetch_analytics_wb_stocks_raw(nm_ids, chrt_ids)
            insert_stocks_to_staging(raw_wb, "wb")
            
            time.sleep(1.0)
            
            # Выгрузка FBS (Склады продавца)
            write_json_log("INFO", pipeline_session_id, "PIPELINE", "STOCKS_FBS_START", message="Выгрузка остатков FBS")
            raw_seller = fetch_analytics_seller_stocks_raw(nm_ids, chrt_ids)
            insert_stocks_to_staging(raw_seller, "seller")
            
            time.sleep(1.0)

        write_json_log(
            "INFO",
            pipeline_session_id,
            "PIPELINE",
            "RAW_SALES_FUNNEL_PRODUCTS_START",
            message="Выгрузка аналитики воронки продаж",
        )
        try:
            raw_sales_funnel_products_count = 0
            for day_offset in range(6, -1, -1):
                day = yesterday - timedelta(days=day_offset)
                period = day.isoformat()
                raw_sales_funnel_products_count += load_raw_sales_funnel_products(
                    period_start=period,
                    period_end=period,
                )
                if day_offset > 0:
                    time.sleep(21.0)
            write_json_log(
                "INFO",
                pipeline_session_id,
                "PIPELINE",
                "RAW_SALES_FUNNEL_PRODUCTS_SUCCESS",
                message=(
                    "Данные воронки продаж загружены: "
                    f"{raw_sales_funnel_products_count} строк"
                ),
            )
        except Exception as e:
            write_json_log(
                "ERROR",
                pipeline_session_id,
                "PIPELINE",
                "RAW_SALES_FUNNEL_PRODUCTS_FAILED",
                error=str(e),
                message="Ошибка выгрузки аналитики воронки продаж",
            )
            raise

        write_json_log(
            "INFO",
            pipeline_session_id,
            "PIPELINE",
            "RAW_ADVERT_DATA_START",
            message="Выгрузка сырых данных рекламного кабинета",
        )
        try:
            raw_advert_data_counts = load_raw_advert_data(
                date_from=date_from,
                date_to=date_to,
            )
            write_json_log(
                "INFO",
                pipeline_session_id,
                "PIPELINE",
                "RAW_ADVERT_DATA_SUCCESS",
                message=f"Сырые данные рекламного кабинета загружены: {raw_advert_data_counts}",
            )
            staging_counts = {
                "products": raw_content_cards_count,
                "feedbacks": raw_feedbacks_count,
                "questions": raw_questions_count,
                "orders": len(raw_orders),
                "sales": len(raw_sales),
                "funnel": raw_sales_funnel_products_count,
                "advert_stats": raw_advert_data_counts["raw_advert_v4_fullstats"],
            }
            print(
                f"WB staging load завершён: {staging_counts}"
                f" | Мин. TTL токенов WB: {get_min_wb_token_ttl_days()} дн."
            )
        except Exception as e:
            write_json_log(
                "ERROR",
                pipeline_session_id,
                "PIPELINE",
                "RAW_ADVERT_DATA_FAILED",
                error=str(e),
                message="Ошибка выгрузки сырых данных рекламного кабинета",
            )
            raise

        load_raw_sales_funnel_products_history_stub(enabled=False)
            
        load_financial_reports_from_excel(
            base_dir=os.path.join(ROOT_DIR, "data", "raw_reports")
        )
        load_stock_history_from_excel()
        load_cost_prices_from_google_sheet()
        update_core_layer(pipeline_session_id)
        update_mart_layer(pipeline_session_id)

        duration = time.time() - start_time
        write_json_log("INFO", pipeline_session_id, "PIPELINE", "SUCCESS", message=f"Оптимизированный пайплайн выполнен за {duration:.2f} сек")
        
    except Exception as e:
        write_json_log("CRITICAL", pipeline_session_id, "PIPELINE", "FAILED", error=str(e), message="Пайплайн упал")

if __name__ == "__main__":
    run_pipeline_optimized_test()
