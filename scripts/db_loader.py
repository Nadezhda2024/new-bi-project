import hashlib
import json
import logging
import math
import os
import re
from decimal import Decimal, InvalidOperation
from datetime import datetime
from pathlib import Path

import psycopg2
import psycopg2.extras
from dotenv import load_dotenv
import pandas as pd

load_dotenv()
log = logging.getLogger(__name__)
env_path = Path(__file__).resolve().parent / ".env"
load_dotenv(dotenv_path=env_path)

# Параметры подключения к локальной БД
DB_HOST = os.getenv("DB_HOST", "localhost")
DB_PORT = os.getenv("DB_PORT", "5432")
DB_NAME = os.getenv("DB_NAME", "wb_analytics")
DB_USER = os.getenv("DB_USER", "postgres")
DB_PASSWORD = os.getenv("DB_PASSWORD")

DATABASE_URL = f"host={DB_HOST} port={DB_PORT} dbname={DB_NAME} user={DB_USER} password={DB_PASSWORD}"

def get_db_connection():
    return psycopg2.connect(DATABASE_URL)

def generate_row_hash(order_dict):
    """Генерирует стабильный MD5-хэш от содержимого заказа для контроля изменений."""
    encoded = json.dumps(order_dict, sort_keys=True).encode('utf-8')
    return hashlib.md5(encoded).hexdigest()


def load_stock_history_from_excel():
    """Загружает все Excel-файлы исторических остатков из папки stocs_histoty."""
    root_path = (
        Path(__file__).resolve().parents[1]
        / "data"
        / "stocs_histoty"
    )
    if not root_path.exists():
        log.warning("Папка исторических остатков не найдена: %s", root_path)
        return 0

    file_paths = sorted(
        file_path
        for file_path in root_path.glob("*.xlsx")
        if not file_path.name.startswith("~$")
    )
    if not file_paths:
        log.warning("В папке исторических остатков нет Excel-файлов: %s", root_path)
        return 0

    daily_headers = [
        "Артикул продавца",
        "Название",
        "Артикул WB",
        "Предмет",
        "Бренд",
        "Размер",
        "Склад",
    ]
    new_daily_headers = [
        "Артикул продавца",
        "Название",
        "Артикул WB",
        "Предмет",
        "Бренд",
        "Размер",
        "Страна",
        "Регион",
        "Склад",
        "СГТ-склад",
    ]
    metrics_headers = daily_headers + [
        "Доступность",
        "Заказали, шт",
        "Заказали на сумму, ₽",
        "Выкупили, шт",
        "Выкупили на сумму, ₽",
        "Процент выкупа",
        "Заказы в среднем за ноябрь, шт",
        "Общее среднее кол-во заказов, шт",
        "Остатки на текущий день, шт",
        "Стоимость остатков на текущий день, ₽",
        "Остатки впервые зафиксированы на складе WB",
        "Оборачиваемость текущих остатков",
        "Оборачиваемость средних остатков",
        "В пути к покупателю, шт",
        "В пути от покупателя, шт",
        "Текущая цена с учетом скидок, ₽",
        "Время отсутствия товара на складе",
    ]

    def find_daily_table(raw_sheet):
        for row_index in range(len(raw_sheet)):
            for base_headers in (daily_headers, new_daily_headers):
                values = raw_sheet.iloc[
                    row_index,
                    :len(base_headers),
                ].tolist()
                if values != base_headers:
                    continue
                date_values = raw_sheet.iloc[
                    row_index,
                    len(base_headers):,
                ].tolist()
                date_values = [
                    value for value in date_values
                    if not pd.isna(value)
                ]
                if date_values and all(
                    re.fullmatch(r"\d{2}\.\d{2}\.\d{4}", str(value))
                    for value in date_values
                ):
                    return row_index, base_headers
        return None

    def find_metrics_table(raw_sheet):
        for row_index in range(len(raw_sheet)):
            values = raw_sheet.iloc[row_index].tolist()
            if values == metrics_headers:
                return row_index, "old"
            if values[:len(new_daily_headers)] == new_daily_headers:
                return row_index, "new"
        return None

    def clean_optional_text(value):
        if pd.isna(value):
            return None
        text = str(value).strip()
        return text or None

    def clean_int(value):
        if pd.isna(value) or str(value).strip() in ("", "nan", "NaT"):
            return None
        number = Decimal(str(value).strip().replace(" ", "").replace(",", "."))
        if number != number.to_integral_value():
            raise ValueError(f"Ожидалось целое число: {value!r}")
        return int(number)

    def clean_decimal(value):
        if pd.isna(value) or str(value).strip() in ("", "nan", "NaT"):
            return None
        normalized = str(value).strip().replace(" ", "").replace(",", ".")
        try:
            return Decimal(normalized)
        except InvalidOperation as exc:
            raise ValueError(f"Некорректное число: {value!r}") from exc

    def parse_filename_period(file_name):
        date_values = re.findall(
            r"(?<!\d)(\d{2}[.-]\d{2}[.-]\d{4})(?!\d)",
            file_name,
        )
        parsed_dates = [
            datetime.strptime(value, "%d-%m-%Y").date()
            if "-" in value
            else datetime.strptime(value, "%d.%m.%Y").date()
            for value in date_values
        ]
        if not parsed_dates:
            raise ValueError(
                f"Не удалось определить период из имени файла: {file_name}"
            )
        return min(parsed_dates), max(parsed_dates)

    def make_hash(file_path, table_name, values):
        hash_payload = {
            "table": table_name,
            "source_filename": file_path.name,
            "values": [str(value) if value is not None else None for value in values],
        }
        return generate_row_hash(hash_payload)

    def load_file(file_path):
        workbooks = pd.read_excel(
            file_path,
            sheet_name=None,
            header=None,
            dtype=object,
        )
        daily_header_row = None
        daily_base_headers = None
        metrics_header_row = None
        metrics_layout = None
        daily_sheet = None
        metrics_sheet = None

        for raw_sheet in workbooks.values():
            if daily_header_row is None:
                daily_table = find_daily_table(raw_sheet)
                if daily_table is not None:
                    daily_header_row, daily_base_headers = daily_table
                    daily_sheet = raw_sheet
            if metrics_header_row is None:
                metrics_table = find_metrics_table(raw_sheet)
                if metrics_table is not None:
                    metrics_header_row, metrics_layout = metrics_table
                    metrics_sheet = raw_sheet

        if metrics_sheet is None:
            raise ValueError(
                "На листах файла не найдена таблица "
                "«Остатки по КТ по размерам»"
            )

        date_columns = []
        daily_rows = []
        if daily_sheet is not None:
            daily_header = daily_sheet.iloc[daily_header_row].tolist()
            date_columns = [
                value
                for value in daily_header[len(daily_base_headers):]
                if not pd.isna(value)
            ]
            daily_df = daily_sheet.iloc[daily_header_row + 1:].copy()
            daily_df.columns = daily_header
            daily_df = daily_df.dropna(how="all")

            daily_value_indexes = (
                (0, 1, 2, 3, 4, 5, 6)
                if daily_base_headers == daily_headers
                else (0, 1, 2, 3, 4, 5, 8)
            )
            for _, source_row in daily_df.iterrows():
                supplier_article = clean_optional_text(
                    source_row.iloc[daily_value_indexes[0]]
                )
                title = clean_optional_text(
                    source_row.iloc[daily_value_indexes[1]]
                )
                nm_id = clean_int(source_row.iloc[daily_value_indexes[2]])
                subject_name = clean_optional_text(
                    source_row.iloc[daily_value_indexes[3]]
                )
                brand_name = clean_optional_text(
                    source_row.iloc[daily_value_indexes[4]]
                )
                tech_size = clean_optional_text(
                    source_row.iloc[daily_value_indexes[5]]
                )
                warehouse_name = clean_optional_text(
                    source_row.iloc[daily_value_indexes[6]]
                )

                for date_column in date_columns:
                    snapshot_date = datetime.strptime(
                        str(date_column),
                        "%d.%m.%Y",
                    ).date()
                    quantity = clean_int(source_row.loc[date_column])
                    values = (
                        snapshot_date,
                        supplier_article,
                        title,
                        nm_id,
                        subject_name,
                        brand_name,
                        tech_size,
                        warehouse_name,
                        quantity,
                    )
                    daily_rows.append(
                        values
                        + (file_path.name, make_hash(file_path, "daily", values))
                    )

        metrics_header = metrics_sheet.iloc[metrics_header_row].tolist()
        if (
            metrics_layout == "old"
            and metrics_header != metrics_headers
        ) or (
            metrics_layout == "new"
            and metrics_header[:len(new_daily_headers)] != new_daily_headers
        ):
            raise ValueError(
                "Заголовки таблицы «Остатки по КТ по размерам» не совпадают"
            )

        metrics_df = metrics_sheet.iloc[metrics_header_row + 1:].copy()
        metrics_df.columns = metrics_header
        metrics_df = metrics_df.dropna(how="all")

        parsed_dates = [
            datetime.strptime(str(date_column), "%d.%m.%Y").date()
            for date_column in date_columns
        ]
        if parsed_dates:
            period_start = min(parsed_dates)
            period_end = max(parsed_dates)
        else:
            period_start, period_end = parse_filename_period(file_path.name)

        metrics_rows = []
        for _, source_row in metrics_df.iterrows():
            if metrics_layout == "old":
                metric_value_indexes = range(24)
            else:
                metric_value_indexes = (
                    0, 1, 2, 3, 4, 5, 8, 10, 11, 12, 13, 14, 15,
                    17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27,
                )
            metric_values = [
                source_row.iloc[index]
                for index in metric_value_indexes
            ]
            values = (
                clean_optional_text(metric_values[0]),
                clean_optional_text(metric_values[1]),
                clean_int(metric_values[2]),
                clean_optional_text(metric_values[3]),
                clean_optional_text(metric_values[4]),
                clean_optional_text(metric_values[5]),
                clean_optional_text(metric_values[6]),
                clean_optional_text(metric_values[7]),
                clean_int(metric_values[8]),
                clean_decimal(metric_values[9]),
                clean_int(metric_values[10]),
                clean_decimal(metric_values[11]),
                clean_decimal(metric_values[12]),
                clean_decimal(metric_values[13]),
                clean_decimal(metric_values[14]),
                clean_int(metric_values[15]),
                clean_decimal(metric_values[16]),
                clean_optional_text(metric_values[17]),
                clean_optional_text(metric_values[18]),
                clean_optional_text(metric_values[19]),
                clean_int(metric_values[20]),
                clean_int(metric_values[21]),
                clean_decimal(metric_values[22]),
                clean_optional_text(metric_values[23]),
            )
            row_values = (period_start, period_end) + values
            metrics_rows.append(
                row_values
                + (file_path.name, make_hash(file_path, "metrics", row_values))
            )

        if not metrics_rows:
            raise ValueError("В Excel-файле не найдено данных для загрузки")

        conn = get_db_connection()
        try:
            with conn.cursor() as cur:
                inserted_daily = []
                if daily_rows:
                    inserted_daily = psycopg2.extras.execute_values(
                        cur,
                        """
                        INSERT INTO staging.raw_stock_history_daily (
                            snapshot_date, supplier_article, title, nm_id,
                            subject_name, brand_name, tech_size, warehouse_name,
                            quantity, source_filename, _row_hash
                        ) VALUES %s
                        ON CONFLICT (_row_hash) DO NOTHING
                        RETURNING _row_hash
                        """,
                        daily_rows,
                        page_size=500,
                        fetch=True,
                    )
                inserted_metrics = psycopg2.extras.execute_values(
                    cur,
                    """
                    INSERT INTO staging.raw_stock_history_metrics (
                        period_start, period_end, supplier_article, title, nm_id,
                        subject_name, brand_name, tech_size, warehouse_name,
                        availability, order_count, order_sum, buyout_count,
                        buyout_sum, buyout_percent, avg_orders_count_per_day,
                        avg_orders_count_total, quantity, stock_amount,
                        stock_first_fixed_date, current_stock_turnover,
                        average_stock_turnover, in_way_to_client,
                        in_way_from_client, current_price_with_discount,
                        stock_absence_time, source_filename, _row_hash
                    ) VALUES %s
                    ON CONFLICT (_row_hash) DO NOTHING
                    RETURNING _row_hash
                    """,
                    metrics_rows,
                    page_size=500,
                    fetch=True,
                )
            conn.commit()
            log.info(
                "Исторические остатки загружены из %s: daily=%d "
                "(дубликатов=%d), metrics=%d (дубликатов=%d)",
                file_path.name,
                len(inserted_daily),
                len(daily_rows) - len(inserted_daily),
                len(inserted_metrics),
                len(metrics_rows) - len(inserted_metrics),
            )
            return len(inserted_daily) + len(inserted_metrics)
        except Exception as exc:
            conn.rollback()
            log.error(
                "Ошибка при загрузке исторических остатков из %s: %s",
                file_path.name,
                exc,
            )
            raise
        finally:
            conn.close()

    total_inserted = 0
    for file_path in file_paths:
        total_inserted += load_file(file_path)
    return total_inserted

def insert_orders_to_staging(raw_orders):
    """Трансформирует ключи JSON в lowercase_with_underscores и делает пакетный upsert."""
    if not raw_orders:
        log.warning("⚠️ Нет данных для загрузки в базу")
        return

    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            rows_to_insert = []
            
            for o in raw_orders:
                # Генерируем хэш оригинального JSON до наших преобразований
                row_hash = generate_row_hash(o)
                # 3. Страховка для srid (первичного ключа): берем srid, иначе id, иначе gNumber
                srid_key = o.get("srid") or o.get("id") or o.get("gNumber")
                 # -------------------------------
                 # --- ЛОГИРОВАНИЕ АНОМАЛИЙ И ЗАЩИТНЫЙ ПРОПУСК ---
                if not srid_key:
                    log.error(f"❌ АНОМАЛИЯ: Обнаружен заказ без ID в ответе API WB: {o}")
                    continue  # Пропускаем только этот конкретный дефектный объект, чтобы не уронить весь батч
                # -----------------------------------------------
                row = (
                    str(srid_key),                                       # srid
                    o.get("date"),                                       # date
                    o.get("lastChangeDate") or o.get("date"),            # last_change_date
                    o.get("warehouseName"),                              # warehouse_name
                    o.get("warehouseType"),                              # warehouse_type
                    o.get("countryName"),                                # country_name
                    o.get("oblastOkrugName"),                            # oblast_okrug_name
                    o.get("regionName"),                                 # region_name
                    o.get("supplierArticle"),                            # supplier_article
                    o.get("nmId"),                                       # nm_id
                    o.get("barcode"),                                    # barcode
                    o.get("category"),                                   # category
                    o.get("subject"),                                    # subject
                    o.get("brand"),                                      # brand
                    o.get("techSize"),                                   # tech_size
                    o.get("incomeID"),                                   # income_id
                    o.get("isSupply"),                                   # is_supply
                    o.get("isRealization"),                              # is_realization
                    o.get("totalPrice"),                                 # total_price
                    o.get("discountPercent"),                            # discount_percent
                    o.get("spp"),                                        # spp
                    o.get("finishedPrice"),                              # finished_price
                    o.get("priceWithDisc"),                              # price_with_disc
                    o.get("isCancel", False),                            # is_cancel
                    o.get("cancelDate"),                                 # cancel_date
                    o.get("sticker"),                                    # sticker
                    str(o.get("gNumber")) if o.get("gNumber") else None, # g_number
                    row_hash                                             # _row_hash
                )
                rows_to_insert.append(row)

            # Выполняем быструю вставку пачками по 500 строк
            # Если srid и last_change_date совпадают, мы обновляем хэш строки и цену
            log.info(f"💾 Запись {len(rows_to_insert)} строк в staging.orders...")
            psycopg2.extras.execute_values(
                cur,
                """
                INSERT INTO staging.orders (
                    srid, date, last_change_date, warehouse_name, warehouse_type,
                    country_name, oblast_okrug_name, region_name, supplier_article, nm_id,
                    barcode, category, subject, brand, tech_size, income_id,
                    is_supply, is_realization, total_price, discount_percent, spp,
                    finished_price, price_with_disc, is_cancel, cancel_date, sticker,
                    g_number, _row_hash
                ) VALUES %s
                ON CONFLICT (srid, last_change_date) DO UPDATE SET
                    total_price    = EXCLUDED.total_price,
                    finished_price = EXCLUDED.finished_price,
                    _row_hash      = EXCLUDED._row_hash,
                    _loaded_at     = CURRENT_TIMESTAMP
                """,
                rows_to_insert,
                page_size=500
            )
            
        conn.commit()
        log.info("✅ Пакетная загрузка в staging.orders завершена успешно!")
    except Exception as e:
        conn.rollback()
        log.error(f"❌ Критическая ошибка при записи в БД: {e}")
        raise
    finally:
        conn.close()
def insert_sales_to_staging(raw_sales):
    """Трансформирует ключи JSON продаж и делает пакетный upsert в staging.sales."""
    if not raw_sales:
        log.warning("⚠️ Нет данных продаж для загрузки в базу")
        return

    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            rows_to_insert = []
            
            for s in raw_sales:
                row_hash = generate_row_hash(s)
                
                sale_id = s.get("saleID")
                
                # Логирование аномалий
                if not sale_id:
                    log.error(f"❌ АНОМАЛИЯ: Обнаружена строка продажи без saleID: {s}")
                    continue
                
                # В отличие от заказов, у продаж цены в API идут сразу в рублях, а не в копейках
                row = (
                    str(sale_id),                                        # sale_id
                    str(s.get("srid")) if s.get("srid") else None,       # srid
                    str(s.get("gNumber")) if s.get("gNumber") else None, # g_number
                    s.get("date"),                                       # date
                    s.get("lastChangeDate") or s.get("date"),            # last_change_date (защита от null)
                    s.get("warehouseName"),                              # warehouse_name
                    s.get("warehouseType"),                              # warehouse_type
                    s.get("countryName"),                                # country_name
                    s.get("oblastOkrugName"),                            # oblast_okrug_name
                    s.get("regionName"),                                 # region_name
                    s.get("supplierArticle"),                            # supplier_article
                    s.get("nmId"),                                       # nm_id
                    s.get("barcode"),                                    # barcode
                    s.get("category"),                                   # category
                    s.get("subject"),                                    # subject
                    s.get("brand"),                                      # brand
                    s.get("techSize"),                                   # tech_size
                    s.get("incomeID"),                                   # income_id
                    s.get("isSupply"),                                   # is_supply
                    s.get("isRealization"),                              # is_realization
                    s.get("totalPrice"),                                 # total_price
                    s.get("discountPercent"),                            # discount_percent
                    s.get("spp"),                                        # spp
                    s.get("paymentSaleAmount"),                          # payment_sale_amount
                    s.get("forPay"),                                     # for_pay
                    s.get("finishedPrice"),                              # finished_price
                    s.get("priceWithDisc"),                              # price_with_disc
                    s.get("sticker"),                                    # sticker
                    row_hash                                             # _row_hash
                )
                rows_to_insert.append(row)

            log.info(f"💾 Запись {len(rows_to_insert)} строк в staging.sales...")
            psycopg2.extras.execute_values(
                cur,
                """
                INSERT INTO staging.sales (
                    sale_id, srid, g_number, date, last_change_date, warehouse_name,
                    warehouse_type, country_name, oblast_okrug_name, region_name,
                    supplier_article, nm_id, barcode, category, subject, brand,
                    tech_size, income_id, is_supply, is_realization, total_price,
                    discount_percent, spp, payment_sale_amount, for_pay, finished_price,
                    price_with_disc, sticker, _row_hash
                ) VALUES %s
                ON CONFLICT (sale_id) DO UPDATE SET
                    last_change_date = EXCLUDED.last_change_date,
                    for_pay          = EXCLUDED.for_pay,
                    finished_price   = EXCLUDED.finished_price,
                    _row_hash        = EXCLUDED._row_hash,
                    _loaded_at       = CURRENT_TIMESTAMP
                """,
                rows_to_insert,
                page_size=500
            )
            
        conn.commit()
        log.info("✅ Пакетная загрузка в staging.sales завершена успешно!")
    except Exception as e:
        conn.rollback()
        log.error(f"❌ Критическая ошибка при записи продаж в БД: {e}")
        raise
    finally:
        conn.close()
def insert_products_to_staging(raw_cards):
    """Пакетная вставка карточек товаров в staging.products с поддержкой JSONB полей."""
    if not raw_cards:
        log.warning("⚠️ Нет карточек товаров для загрузки в базу")
        return

    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            rows_to_insert = []
            
            for c in raw_cards:
                row_hash = generate_row_hash(c)
                nm_id = c.get("nmID")
                
                # Защита от аномалий API: проверяем первичный ключ
                if not nm_id:
                    log.error(f"❌ АНОМАЛИЯ: Обнаружена карточка товара без nmID: {c}")
                    continue
                
                # Упаковываем вложенные массивы и объекты в JSON-строки для Postgres JSONB
                photos_json = json.dumps(c.get("photos", []))
                dimensions_json = json.dumps(c.get("dimensions", {}))
                characteristics_json = json.dumps(c.get("characteristics", []))
                sizes_json = json.dumps(c.get("sizes", []))
                tags_json = json.dumps(c.get("tags", []))
                documents_json = json.dumps(c.get("documents", {}))  # Новый объект 2026 года
                
                row = (
                    int(nm_id),                                          # nm_id
                    c.get("imtID"),                                      # imt_id
                    c.get("subjectID"),                                  # subject_id
                    c.get("subjectName"),                                # subject_name
                    c.get("nmUUID"),                                     # nm_uuid
                    c.get("vendorCode"),                                 # vendor_code
                    c.get("brand"),                                      # brand
                    c.get("title"),                                      # title
                    c.get("description"),                                # description
                    c.get("gtin"),                                       # gtin
                    c.get("kizMarked", False),                           # kiz_marked
                    c.get("needKiz", False),                             # need_kiz
                    c.get("createdAt"),                                  # created_at
                    c.get("updatedAt"),                                  # updated_at
                    photos_json,                                         # photos
                    dimensions_json,                                     # dimensions
                    characteristics_json,                                # characteristics
                    sizes_json,                                          # sizes
                    tags_json,                                           # tags
                    documents_json,                                      # documents
                    row_hash                                             # _row_hash
                )
                rows_to_insert.append(row)

            log.info(f"💾 Запись {len(rows_to_insert)} карточек в staging.products...")
            psycopg2.extras.execute_values(
                cur,
                """
                INSERT INTO staging.products (
                    nm_id, imt_id, subject_id, subject_name, nm_uuid, vendor_code,
                    brand, title, description, gtin, kiz_marked, need_kiz,
                    created_at, updated_at, photos, dimensions, characteristics,
                    sizes, tags, documents, _row_hash
                ) VALUES %s
                ON CONFLICT (nm_id) DO UPDATE SET
                    imt_id              = EXCLUDED.imt_id,
                    vendor_code         = EXCLUDED.vendor_code,
                    title               = EXCLUDED.title,
                    brand               = EXCLUDED.brand,
                    description         = EXCLUDED.description,
                    updated_at          = EXCLUDED.updated_at,
                    photos              = EXCLUDED.photos,
                    dimensions          = EXCLUDED.dimensions,
                    characteristics     = EXCLUDED.characteristics,
                    sizes               = EXCLUDED.sizes,
                    documents           = EXCLUDED.documents,
                    _row_hash           = EXCLUDED._row_hash,
                    _loaded_at          = CURRENT_TIMESTAMP
                """,
                rows_to_insert,
                page_size=500
            )
            
        conn.commit()
        log.info("✅ Пакетная загрузка в staging.products завершена успешно!")
    except Exception as e:
        conn.rollback()
        log.error(f"❌ Критическая ошибка при записи карточек в БД: {e}")
        raise
    finally:
        conn.close()
        
def insert_stocks_to_staging(raw_stocks, stock_type):
    """Пакетная вставка физических остатков в staging.stocks (FBO/FBS)"""
    if not raw_stocks:
        log.warning(f"⚠️ Нет данных остатков типа {stock_type} для записи в БД")
        return

    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            rows_to_insert = []
            for s in raw_stocks:
                row_hash = generate_row_hash(s)
                chrt_id = s.get("chrtId")
                warehouse_id = s.get("warehouseId")
                
                if not chrt_id or warehouse_id is None:
                    continue
                
                row = (
                    s.get("nmId"),
                    int(chrt_id),
                    int(warehouse_id),
                    s.get("warehouseName", "Неизвестный склад"),
                    s.get("regionName", "Неизвестный регион"),
                    int(s.get("quantity", 0)),
                    int(s.get("inWayToClient", 0)),
                    int(s.get("inWayFromClient", 0)),
                    stock_type
                )
                rows_to_insert.append((*row, row_hash))

            psycopg2.extras.execute_values(
                cur,
                """
                INSERT INTO staging.stocks (
                    nm_id, chrt_id, warehouse_id, warehouse_name, region_name,
                    quantity, in_way_to_client, in_way_from_client, stock_type, _row_hash
                ) VALUES %s
                ON CONFLICT (chrt_id, warehouse_id, snapshot_date) DO UPDATE SET
                    quantity           = EXCLUDED.quantity,
                    in_way_to_client   = EXCLUDED.in_way_to_client,
                    in_way_from_client = EXCLUDED.in_way_from_client,
                    _row_hash          = EXCLUDED._row_hash,
                    _loaded_at         = CURRENT_TIMESTAMP
                """,
                rows_to_insert, page_size=500
            )
        conn.commit()
        log.info(f"✅ Физические остатки ({stock_type}) успешно сохранены.")
    except Exception as e:
        conn.rollback()
        log.error(f"❌ Ошибка записи физических остатков: {e}")
        raise
    finally:
        conn.close()


def insert_stock_analytics_to_staging(raw_items):
    """Пакетная вставка бизнес-показателей товара в staging.stock_analytics"""
    if not raw_items:
        log.warning("⚠️ Нет аналитических данных по товарам для записи")
        return

    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            rows_to_insert = []
            for item in raw_items:
                row_hash = generate_row_hash(item)
                nm_id = item.get("nmID")
                metrics = item.get("metrics", {})
                
                if not nm_id:
                    continue
                
                turnover_days = metrics.get("avgStockTurnover", {}).get("days", 0)
                
                row = (
                    int(nm_id),
                    int(metrics.get("ordersCount", 0)),
                    int(metrics.get("buyoutCount", 0)),
                    int(metrics.get("stockCount", 0)),
                    int(turnover_days),
                    metrics.get("availability", "unknown")
                )
                rows_to_insert.append((*row, row_hash))

            psycopg2.extras.execute_values(
                cur,
                """
                INSERT INTO staging.stock_analytics (
                    nm_id, orders_count, buyout_count, stock_count, turnover_days, availability_status, _row_hash
                ) VALUES %s
                ON CONFLICT (nm_id, snapshot_date) DO UPDATE SET
                    orders_count        = EXCLUDED.orders_count,
                    buyout_count        = EXCLUDED.buyout_count,
                    stock_count         = EXCLUDED.stock_count,
                    turnover_days       = EXCLUDED.turnover_days,
                    availability_status = EXCLUDED.availability_status,
                    _row_hash           = EXCLUDED._row_hash,
                    _loaded_at          = CURRENT_TIMESTAMP
                """,
                rows_to_insert, page_size=500
            )
        conn.commit()
        log.info("✅ Глубокая аналитика остатков успешно сохранена.")
    except Exception as e:
        conn.rollback()
        log.error(f"❌ Ошибка записи аналитики остатков: {e}")
        raise
    finally:
        conn.close()


def get_catalog_ids_for_stocks():
    """Вытаскивает списки nm_id и chrt_id из загруженного каталога товаров."""
    conn = get_db_connection()
    nm_ids, chrt_ids = [], []
    try:
        with conn.cursor() as cur:
            cur.execute("""
                SELECT DISTINCT nm_id, (size_elem->>'chrtID')::BIGINT
                FROM staging.products,
                jsonb_array_elements(sizes) AS size_elem
                WHERE size_elem->>'chrtID' IS NOT NULL;
            """)
            for row in cur.fetchall():
                nm_ids.append(int(row[0]))
                chrt_ids.append(int(row[1]))
    finally:
        conn.close()
    return list(set(nm_ids)), list(set(chrt_ids))
def load_financial_reports_from_excel(base_dir="data/raw_reports"):
    """Читает все Excel-отчеты из папок main и sales и загружает их в staging.raw_financial_reports."""
    root_path = Path(base_dir)
    if not root_path.exists():
        log.error(f"Папка с отчетами не найдена: {root_path.resolve()}")
        return

    excel_columns = [
        "№", "Номер поставки", "Предмет", "Код номенклатуры", "Бренд",
        "Артикул поставщика", "Название", "Размер", "Баркод", "Тип документа",
        "Обоснование для оплаты", "Дата заказа покупателем", "Дата продажи", "Кол-во",
        "Цена розничная", "Вайлдберриз реализовал Товар (Пр)",
        "Согласованный продуктовый дисконт, %", "Промокод, %",
        "Итоговая согласованная скидка, %",
        "Цена розничная с учетом согласованной скидки",
        "Размер снижения кВВ из-за рейтинга, %",
        "Размер изменения кВВ из-за акции, %", "Платформенные скидки, %",
        "Размер кВВ, %", "Размер кВВ без НДС, % Базовый", "Итоговый кВВ без НДС, %",
        "Вознаграждение с продаж до вычета услуг поверенного, без НДС",
        "Возмещение за выдачу и возврат товаров на ПВЗ",
        "Компенсация платёжных услуг/Комиссия за интеграцию платёжных сервисов",
        "Размер компенсации платёжных услуг/Комиссии за интеграцию платёжных сервисов, %",
        "Тип платежа: компенсация платёжных услуг/Комиссия за интеграцию платёжных сервисов",
        "Вознаграждение Вайлдберриз (ВВ), без НДС",
        "НДС с Вознаграждения Вайлдберриз",
        "К перечислению Продавцу за реализованный Товар", "Количество доставок",
        "Количество возврата", "Услуги по доставке товара покупателю",
        "Дата начала действия фиксации", "Дата конца действия фиксации",
        "Признак услуги платной доставки", "Общая сумма штрафов",
        "Корректировка Вознаграждения Вайлдберриз (ВВ)",
        "Виды доставок, штрафов и корректировок ВВ", "Стикер МП",
        "Наименование банка-эквайера", "Номер офиса",
        "Наименование офиса доставки", "ИНН партнера", "Партнер", "Склад",
        "Страна", "Тип коробов", "Номер таможенной декларации",
        "Номер сборочного задания", "Код маркировки", "ШК", "Srid",
        "Возмещение издержек по перемещению и операционной обработке товара",
        "Организатор перевозки", "Хранение", "Удержания",
        "Услуга по обработке Товара",
        "Фиксированный коэффициент склада по поставке",
        "Признак продажи юридическому лицу",
        "Номер короба для обработки товара",
        "Скидка по программе софинансирования", "Скидка Wibes, %",
        "Компенсация скидки по программе лояльности",
        "Стоимость участия в программе лояльности",
        "Сумма баллов, удержанных по программе лояльности", "Id корзины заказа",
        "Разовое изменение срока перечисления денежных средств",
        "Id собственной акции продавца с дополнительной скидкой",
        "Размер дополнительной скидки по собственной акции продавца, %",
        "Способы продажи и тип товара",
        "Уникальный идентификатор скидки лояльности от продавца",
        "Размер скидки лояльности от продавца, %", "Id промокода",
        "Скидка за промокод, %", "Id подменного артикула",
        "Скидка по подменному артикулу, %",
        "Оптовая скидка для бизнеса, %", "ИНН покупателя-юрлица или ИП",
        "Оплата социальным сертификатом", "Коэффициент доставки",
        "КПП покупателя-юрлица", "Номер УПД или УКД", "Дата УПД или УКД"
    ]

    db_columns = [
        "report_id", "report_type", "date_from", "date_to", "source_filename", "_row_hash",
        "row_num", "gi_id", "subject_name", "nm_id", "brand_name", "supplier_article",
        "title", "tech_size", "barcode", "doc_type_name", "supplier_oper_name",
        "order_date", "sale_date", "quantity", "retail_price", "retail_amount",
        "sale_percent", "promocode_percent", "total_agreed_discount_percent",
        "retail_price_with_disc_rub", "rating_kvv_reduction_percent",
        "promo_kvv_change_percent", "platform_discounts_percent", "commission_percent",
        "base_kvv_no_vat_percent", "final_kvv_no_vat_percent",
        "sales_reward_before_agent_no_vat", "pvz_delivery_return_compensation",
        "acquiring_fee", "acquiring_percent", "payment_processing_type",
        "ppvz_vw", "ppvz_vw_nds", "ppvz_for_pay", "delivery_amount", "return_amount",
        "delivery_rub", "fix_tariff_date_from", "fix_tariff_date_to",
        "paid_delivery_flag", "penalty_rub", "additional_payment", "bonus_type_name",
        "sticker_id", "acquiring_bank", "office_id", "office_name", "partner_inn",
        "partner_name", "warehouse_name", "site_country", "gi_box_type_name",
        "declaration_number", "srid_task_number", "kiz", "shk", "srid",
        "rebill_logistic_cost", "rebill_logistic_org", "storage_fee", "deduction",
        "acceptance_fee", "fixed_warehouse_coeff", "is_legal_entity", "trbx_id",
        "cashbacks_discount", "wibes_discount_percent",
        "loyalty_discount_compensation", "loyalty_program_fee",
        "loyalty_points_deducted", "order_basket_id",
        "one_time_payout_term_change", "seller_promo_id",
        "seller_promo_discount_percent", "sale_methods_and_item_type",
        "seller_loyalty_discount_id", "seller_loyalty_discount_percent",
        "promocode_id", "promocode_discount_percent", "substitute_article_id",
        "substitute_article_discount_percent", "b2b_wholesale_discount_percent",
        "buyer_inn", "social_certificate_payment", "dlv_prc", "buyer_kpp",
        "upd_ukd_number", "upd_ukd_date"
    ]

    int_cols = {"№", "Код номенклатуры", "Кол-во", "Количество доставок", "Количество возврата", "Номер офиса"}
    float_cols = {
        "Цена розничная", "Вайлдберриз реализовал Товар (Пр)",
        "Согласованный продуктовый дисконт, %", "Промокод, %",
        "Итоговая согласованная скидка, %",
        "Цена розничная с учетом согласованной скидки",
        "Размер снижения кВВ из-за рейтинга, %",
        "Размер изменения кВВ из-за акции, %", "Платформенные скидки, %",
        "Размер кВВ, %", "Размер кВВ без НДС, % Базовый", "Итоговый кВВ без НДС, %",
        "Вознаграждение с продаж до вычета услуг поверенного, без НДС",
        "Возмещение за выдачу и возврат товаров на ПВЗ",
        "Компенсация платёжных услуг/Комиссия за интеграцию платёжных сервисов",
        "Размер компенсации платёжных услуг/Комиссии за интеграцию платёжных сервисов, %",
        "Вознаграждение Вайлдберриз (ВВ), без НДС",
        "НДС с Вознаграждения Вайлдберриз",
        "К перечислению Продавцу за реализованный Товар",
        "Услуги по доставке товара покупателю", "Общая сумма штрафов",
        "Корректировка Вознаграждения Вайлдберриз (ВВ)",
        "Возмещение издержек по перемещению и операционной обработке товара",
        "Хранение", "Удержания", "Услуга по обработке Товара",
        "Фиксированный коэффициент склада по поставке",
        "Скидка по программе софинансирования", "Скидка Wibes, %",
        "Компенсация скидки по программе лояльности",
        "Стоимость участия в программе лояльности",
        "Сумма баллов, удержанных по программе лояльности",
        "Размер дополнительной скидки по собственной акции продавца, %",
        "Размер скидки лояльности от продавца, %", "Скидка за промокод, %",
        "Скидка по подменному артикулу, %", "Оптовая скидка для бизнеса, %",
        "Коэффициент доставки"
    }

    def clean_val(col_name, val):
        if pd.isna(val) or str(val).strip() in ("", "None", "nan", "NaT"):
            return None

        def parse_number():
            value = "".join(str(val).split())
            if "," in value and "." in value:
                decimal_separator = "," if value.rfind(",") > value.rfind(".") else "."
                grouping_separator = "." if decimal_separator == "," else ","
                value = value.replace(grouping_separator, "")
                value = value.replace(decimal_separator, ".")
            elif "," in value:
                value = value.replace(",", ".")
            elif value.count(".") > 1:
                value = value.replace(".", "")

            try:
                return Decimal(value)
            except InvalidOperation as exc:
                raise ValueError(
                    f"Некорректное число в колонке {col_name!r}: {val!r}"
                ) from exc

        if col_name in int_cols:
            number = parse_number()
            if number != number.to_integral_value():
                raise ValueError(
                    f"Ожидалось целое число в колонке {col_name!r}: {val!r}"
                )
            return int(number)
        if col_name in float_cols:
            return round(float(parse_number()), 4)
        s = str(val).strip()
        if s.endswith(".0") and col_name in {"Номер поставки", "Баркод", "ИНН партнера", "ШК", "ИНН покупателя-юрлица или ИП", "КПП покупателя-юрлица"}:
            return s[:-2]
        return s

    conn = get_db_connection()
    total_loaded = 0
    try:
        with conn.cursor() as cur:
            for report_type in ("main", "sales"):
                folder = root_path / report_type
                if not folder.exists():
                    continue

                for file_path in sorted(folder.glob("*.xlsx")):
                    if file_path.name.startswith("~$"):
                        continue

                    match = re.search(
                        r"№(?P<report_id>\d+)_\s*(?P<date_from>\d{4}-\d{2}-\d{2}|\d{2}\.\d{2}\.\d{4})"
                        r"(?:_|-|\s+по\s+)(?P<date_to>\d{4}-\d{2}-\d{2}|\d{2}\.\d{2}\.\d{4})",
                        file_path.name,
                    )
                    report_id = int(match.group("report_id")) if match else None
                    date_from = match.group("date_from") if match else None
                    date_to = match.group("date_to") if match else None
                    if date_from and "." in date_from:
                        date_from = datetime.strptime(date_from, "%d.%m.%Y").strftime("%Y-%m-%d")
                    if date_to and "." in date_to:
                        date_to = datetime.strptime(date_to, "%d.%m.%Y").strftime("%Y-%m-%d")

                    log.info(f"Чтение файла: {file_path.name} (тип: {report_type}, отчет №{report_id})")
                    df = pd.read_excel(file_path, dtype=object)

                    rows_to_insert = []
                    for _, df_row in df.iterrows():
                        cleaned_values = [clean_val(col, df_row.get(col)) for col in excel_columns]
                        hash_payload = {
                            "report_type": report_type,
                            "report_id": report_id,
                            "values": cleaned_values
                        }
                        row_hash = generate_row_hash(hash_payload)
                        meta_values = [report_id, report_type, date_from, date_to, file_path.name, row_hash]
                        rows_to_insert.append(tuple(meta_values + cleaned_values))

                    if rows_to_insert:
                        cols_sql = ", ".join(db_columns)
                        psycopg2.extras.execute_values(
                            cur,
                            f"""
                            INSERT INTO staging.raw_financial_reports ({cols_sql})
                            VALUES %s
                            ON CONFLICT (_row_hash) DO NOTHING
                            """,
                            rows_to_insert,
                            page_size=500
                        )
                    total_loaded += len(rows_to_insert)
        conn.commit()
        log.info(f"Обработка всех финансовых отчетов завершена. Всего обработано строк: {total_loaded}")
    except Exception as e:
        conn.rollback()
        log.error(f"Ошибка при загрузке финансовых отчетов: {e}")
        raise
    finally:
        conn.close()


def load_cost_prices_from_google_sheet():
    """Загружает себестоимость товаров из Google Sheets в staging.cost_prices."""
    sheet_url = os.getenv("COST_PRICE_SHEET_URL")
    if not sheet_url or not sheet_url.strip():
        log.error("Переменная окружения COST_PRICE_SHEET_URL не задана.")
        return
    sheet_url = sheet_url.strip()

    conn = None
    try:
        df = pd.read_csv(sheet_url, dtype=str)
        columns = [
            "Дата",
            "supplier_article",
            "subject_name",
            "barcode",
            "Себестоимость",
            "Комментарий",
        ]
        missing_columns = [column for column in columns if column not in df.columns]
        if missing_columns:
            raise ValueError(
                f"В таблице себестоимости отсутствуют колонки: {', '.join(missing_columns)}"
            )

        df = df[columns]
        rows_to_insert = []

        def clean_optional_text(value):
            if pd.isna(value):
                return None
            text = str(value)
            return None if not text.strip() else text

        for date_value, article, subject, barcode_value, price_value, comment in df.itertuples(
            index=False, name=None
        ):
            barcode = clean_optional_text(barcode_value)
            if barcode is not None:
                barcode = "".join(barcode.split())
                if barcode.endswith(".0"):
                    barcode = barcode[:-2]

            price_text = clean_optional_text(price_value)
            if price_text is None and barcode is None:
                continue

            valid_from = clean_optional_text(date_value)
            if valid_from is not None:
                valid_from = pd.to_datetime(valid_from, dayfirst=True).strftime("%Y-%m-%d")

            cost_price = None
            if price_text is not None:
                normalized_price = "".join(price_text.split()).replace(",", ".")
                try:
                    cost_price = float(normalized_price)
                except (TypeError, ValueError) as exc:
                    raise ValueError(
                        f"Некорректная себестоимость: {price_value!r}"
                    ) from exc
                if not math.isfinite(cost_price):
                    raise ValueError(f"Некорректная себестоимость: {price_value!r}")

            supplier_article = clean_optional_text(article)
            subject_name = clean_optional_text(subject)
            comment = clean_optional_text(comment)
            hash_payload = {
                "valid_from": valid_from,
                "supplier_article": supplier_article,
                "subject_name": subject_name,
                "barcode": barcode,
                "cost_price": (
                    format(cost_price, ".15g") if cost_price is not None else None
                ),
                "comment": comment,
            }
            row_hash = generate_row_hash(hash_payload)
            rows_to_insert.append(
                (
                    valid_from,
                    supplier_article,
                    subject_name,
                    barcode,
                    cost_price,
                    comment,
                    row_hash,
                )
            )

        if not rows_to_insert:
            log.info(
                "Загрузка себестоимости завершена: загружено строк — 0 "
                "(нет строк для загрузки)."
            )
            return

        conn = get_db_connection()
        with conn.cursor() as cur:
            inserted_rows = psycopg2.extras.execute_values(
                cur,
                """
                INSERT INTO staging.cost_prices (
                    valid_from, supplier_article, subject_name, barcode,
                    cost_price, comment, _row_hash
                ) VALUES %s
                ON CONFLICT (_row_hash) DO NOTHING
                RETURNING _row_hash
                """,
                rows_to_insert,
                page_size=500,
                fetch=True,
            )

        conn.commit()
        inserted_count = len(inserted_rows)
        log.info(
            "Загрузка себестоимости завершена: загружено строк — %d, "
            "дубликатов пропущено — %d.",
            inserted_count,
            len(rows_to_insert) - inserted_count,
        )
    except Exception as exc:
        if conn is not None:
            conn.rollback()
        log.error("Ошибка при загрузке себестоимости из Google Sheets: %s", exc)
        raise
    finally:
        if conn is not None:
            conn.close()


def _ozon_int(value):
    if value is None or value == "":
        return None
    return int(value)


def _ozon_decimal(value):
    if value is None or value == "":
        return None
    if isinstance(value, dict):
        value = value.get("amount")
    return Decimal(str(value).strip().replace(" ", "").replace(",", "."))


def _ozon_date(value):
    if value is None or value == "":
        return None
    text = str(value)
    if (
        len(text) == 10
        and text[2] == "."
        and text[5] == "."
    ):
        return datetime.strptime(text, "%d.%m.%Y").date()
    return datetime.fromisoformat(text.replace("Z", "+00:00")).date()


def _ozon_datetime(value):
    if value is None or value == "":
        return None
    text = str(value)
    if (
        len(text) == 10
        and text[2] == "."
        and text[5] == "."
    ):
        return datetime.strptime(text, "%d.%m.%Y")
    if (
        len(text) >= 19
        and text[2] == "."
        and text[5] == "."
    ):
        return datetime.strptime(text[:19], "%d.%m.%Y %H:%M:%S")
    return datetime.fromisoformat(text.replace("Z", "+00:00"))


def _ozon_amount(value):
    if isinstance(value, dict):
        return value.get("amount")
    return value


def _ozon_currency(value):
    return value.get("currency") if isinstance(value, dict) else None


def _upsert_ozon_rows(
    cursor,
    table_name,
    columns,
    conflict_columns,
    rows,
):
    if not rows:
        return 0
    update_columns = [
        column
        for column in columns
        if column not in conflict_columns
        and column not in {"raw_payload", "_row_hash"}
    ]
    update_sql = ", ".join(
        f"{column} = EXCLUDED.{column}" for column in update_columns
    )
    update_sql += ", _loaded_at = CURRENT_TIMESTAMP"
    conflict_sql = ", ".join(conflict_columns)
    full_table_name = f"staging.{table_name}"
    psycopg2.extras.execute_values(
        cursor,
        f"""
        INSERT INTO {full_table_name} ({", ".join(columns)})
        VALUES %s
        ON CONFLICT ({conflict_sql}) DO UPDATE SET
            {update_sql}
        WHERE EXCLUDED._row_hash IS DISTINCT FROM
            {full_table_name}._row_hash
        """,
        rows,
        page_size=500,
    )
    return len(rows)


def _ozon_row(raw_payload):
    return (
        psycopg2.extras.Json(raw_payload),
        generate_row_hash(raw_payload),
    )


def _ozon_json(value):
    return psycopg2.extras.Json(value)


def _ozon_posting_rows(postings):
    rows = []
    for posting in postings:
        for product in posting.get("products", []):
            raw_payload = posting
            rows.append(
                (
                    posting.get("posting_number"),
                    _ozon_int(posting.get("order_id")),
                    posting.get("status"),
                    _ozon_datetime(posting.get("created_at")),
                    _ozon_datetime(posting.get("in_process_at")),
                    _ozon_int(product.get("sku")),
                    product.get("offer_id"),
                    product.get("name"),
                    _ozon_int(product.get("quantity")),
                    _ozon_decimal(product.get("price")),
                    _ozon_decimal(product.get("payout")),
                    _ozon_decimal(product.get("commission_amount")),
                    _ozon_int(posting.get("warehouse_id")),
                    posting.get("warehouse_name"),
                    posting.get("cluster_from"),
                    posting.get("cluster_to"),
                    *_ozon_row(raw_payload),
                )
            )
    return rows


def _ozon_accrual_by_day_rows(accruals):
    rows = []
    for accrual in accruals:
        common = (
            _ozon_int(accrual.get("accrual_id")),
            _ozon_date(accrual.get("date")),
            accrual.get("unit_number"),
            accrual.get("accrued_category"),
            (
                accrual.get("posting", {}).get("posting_number")
                if isinstance(accrual.get("posting"), dict)
                else None
            ),
            _ozon_decimal(accrual.get("total_amount")),
            _ozon_currency(accrual.get("total_amount")),
        )
        raw_payload = accrual
        nested_rows = []

        item_fees = accrual.get("item_fees") or {}
        for item_index, item_fee in enumerate(item_fees.get("fees", [])):
            sku = item_fee.get("sku")
            quantity = item_fee.get("quantity")
            for fee_index, fee in enumerate(item_fee.get("fees", [])):
                nested_rows.append(
                    (
                        f"item:{item_index}:{fee_index}",
                        "item",
                        fee_index,
                        _ozon_int(fee.get("type_id")),
                        _ozon_int(sku),
                        _ozon_int(quantity),
                        _ozon_decimal(fee.get("accrued")),
                        _ozon_currency(fee.get("accrued")),
                    )
                )

        non_item_fee = accrual.get("non_item_fee")
        if isinstance(non_item_fee, dict):
            nested_rows.append(
                (
                    "non_item:0",
                    "non_item",
                    0,
                    _ozon_int(non_item_fee.get("type_id")),
                    None,
                    None,
                    _ozon_decimal(non_item_fee.get("accrued")),
                    _ozon_currency(non_item_fee.get("accrued")),
                )
            )

        container_fees = accrual.get("container_fees")
        container_list = (
            container_fees.get("fees", [])
            if isinstance(container_fees, dict)
            else container_fees if isinstance(container_fees, list) else []
        )
        for fee_index, fee in enumerate(container_list):
            nested_rows.append(
                (
                    f"container:{fee_index}",
                    "container",
                    fee_index,
                    _ozon_int(fee.get("type_id")),
                    _ozon_int(fee.get("sku")),
                    _ozon_int(fee.get("quantity")),
                    _ozon_decimal(fee.get("accrued")),
                    _ozon_currency(fee.get("accrued")),
                )
            )

        if not nested_rows:
            nested_rows.append(
                ("record:0", "record", 0, None, None, None, None, None)
            )

        raw_json, row_hash = _ozon_row(raw_payload)
        for nested_row in nested_rows:
            rows.append(
                (
                    common[0],
                    nested_row[0],
                    nested_row[1],
                    nested_row[2],
                    common[1],
                    common[2],
                    common[3],
                    common[4],
                    nested_row[3],
                    nested_row[4],
                    nested_row[5],
                    nested_row[6],
                    nested_row[7],
                    common[5],
                    common[6],
                    raw_json,
                    row_hash,
                )
            )
    return rows


def get_ozon_token_ttl_days():
    expires_at = os.getenv("OZON_API_KEY_EXPIRES_AT")
    if not expires_at:
        return "N/A"

    try:
        expires_date = datetime.strptime(expires_at, "%Y-%m-%d").date()
    except ValueError:
        return "N/A"

    if expires_date.strftime("%Y-%m-%d") != expires_at:
        return "N/A"

    return (expires_date - datetime.now().date()).days


def load_ozon_to_staging(date_from=None, date_to=None):
    """Загружает данные Ozon в staging с пакетным идемпотентным upsert."""
    import os

    from scripts.ozon_client import OzonClient

    client = OzonClient()
    load_advert_stats = os.getenv(
        "OZON_LOAD_ADVERT_STATS", "true"
    ).strip().lower() in {"1", "true", "yes", "on"}
    perf_report_timeout_sec = int(
        os.getenv("OZON_PERF_REPORT_TIMEOUT_SEC", "120")
    )
    if perf_report_timeout_sec <= 0:
        raise ValueError("OZON_PERF_REPORT_TIMEOUT_SEC должен быть > 0")
    client.load_advert_stats = False
    client.perf_report_timeout_sec = perf_report_timeout_sec
    conn = None
    try:
        data = client.fetch_all(date_from=date_from, date_to=date_to)
        conn = get_db_connection()
        counts = {}
        with conn.cursor() as cursor:
            product_rows = []
            for item in data["products"]:
                raw_payload = item
                product_rows.append(
                    (
                        _ozon_int(item.get("id") or item.get("product_id")),
                        item.get("offer_id"),
                        _ozon_int(item.get("sku")),
                        item.get("name"),
                        _ozon_int(item.get("description_category_id")),
                        _ozon_int(item.get("type_id")),
                        item.get("barcodes"),
                        _ozon_decimal(item.get("price")),
                        _ozon_decimal(item.get("old_price")),
                        _ozon_decimal(item.get("min_price")),
                        item.get("vat"),
                        item.get("is_archived"),
                        *_ozon_row(raw_payload),
                    )
                )
            counts["ozon_products"] = _upsert_ozon_rows(
                cursor,
                "ozon_products",
                [
                    "product_id",
                    "offer_id",
                    "sku",
                    "name",
                    "description_category_id",
                    "type_id",
                    "barcodes",
                    "price",
                    "old_price",
                    "min_price",
                    "vat",
                    "is_archived",
                    "raw_payload",
                    "_row_hash",
                ],
                ["product_id"],
                product_rows,
            )

            product_attribute_rows = []
            for item in data["product_attributes"]:
                product_id = _ozon_int(item.get("id") or item.get("product_id"))
                if not product_id:
                    continue
                raw_payload = item
                product_attribute_rows.append(
                    (
                        product_id,
                        _ozon_int(item.get("sku")),
                        item.get("offer_id"),
                        item.get("barcode"),
                        item.get("name"),
                        _ozon_int(item.get("description_category_id")),
                        _ozon_int(item.get("type_id")),
                        _ozon_int(item.get("height")),
                        _ozon_int(item.get("depth")),
                        _ozon_int(item.get("width")),
                        item.get("dimension_unit"),
                        _ozon_int(item.get("weight")),
                        item.get("weight_unit"),
                        item.get("primary_image"),
                        item.get("color_image"),
                        _ozon_json(item.get("images")),
                        _ozon_json(item.get("pdf_list")),
                        _ozon_json(item.get("model_info")),
                        _ozon_json(item.get("attributes")),
                        _ozon_json(item.get("complex_attributes")),
                        _ozon_json(item.get("attributes_with_defaults")),
                        *_ozon_row(raw_payload),
                    )
                )
            counts["ozon_product_attributes"] = _upsert_ozon_rows(
                cursor,
                "ozon_product_attributes",
                [
                    "product_id",
                    "sku",
                    "offer_id",
                    "barcode",
                    "name",
                    "description_category_id",
                    "type_id",
                    "height",
                    "depth",
                    "width",
                    "dimension_unit",
                    "weight",
                    "weight_unit",
                    "primary_image",
                    "color_image",
                    "images",
                    "pdf_list",
                    "model_info",
                    "attributes",
                    "complex_attributes",
                    "attributes_with_defaults",
                    "raw_payload",
                    "_row_hash",
                ],
                ["product_id"],
                product_attribute_rows,
            )

            product_rating_rows = []
            for item in data["product_ratings"]:
                raw_payload = item
                product_rating_rows.append(
                    (
                        _ozon_int(item.get("sku")),
                        _ozon_decimal(item.get("rating")),
                        _ozon_json(item.get("groups")),
                        *_ozon_row(raw_payload),
                    )
                )
            counts["ozon_product_rating"] = _upsert_ozon_rows(
                cursor,
                "ozon_product_rating",
                ["sku", "rating", "groups", "raw_payload", "_row_hash"],
                ["sku"],
                product_rating_rows,
            )

            posting_columns = [
                "posting_number",
                "order_id",
                "status",
                "created_at",
                "in_process_at",
                "sku",
                "offer_id",
                "name",
                "quantity",
                "price",
                "payout",
                "commission_amount",
                "warehouse_id",
                "warehouse_name",
                "cluster_from",
                "cluster_to",
                "raw_payload",
                "_row_hash",
            ]
            for kind, table_name in (
                ("fbo", "ozon_postings_fbo"),
                ("fbs", "ozon_postings_fbs"),
            ):
                counts[table_name] = _upsert_ozon_rows(
                    cursor,
                    table_name,
                    posting_columns,
                    ["posting_number", "sku"],
                    _ozon_posting_rows(data[f"postings_{kind}"]),
                )

            stock_rows = []
            snapshot_date = _ozon_date(data["period"]["date_to"])
            for item in data["stocks"]:
                raw_payload = item
                stock_rows.append(
                    (
                        snapshot_date,
                        _ozon_int(item.get("sku")),
                        item.get("offer_id"),
                        _ozon_int(item.get("warehouse_id")),
                        item.get("warehouse_name"),
                        _ozon_int(item.get("cluster_id")),
                        item.get("cluster_name"),
                        _ozon_int(item.get("available_stock_count")),
                        _ozon_int(item.get("valid_stock_count")),
                        _ozon_int(item.get("transit_stock_count")),
                        _ozon_int(item.get("return_from_customer_stock_count")),
                        *_ozon_row(raw_payload),
                    )
                )
            counts["ozon_stocks"] = _upsert_ozon_rows(
                cursor,
                "ozon_stocks",
                [
                    "snapshot_date",
                    "sku",
                    "offer_id",
                    "warehouse_id",
                    "warehouse_name",
                    "cluster_id",
                    "cluster_name",
                    "available_stock_count",
                    "valid_stock_count",
                    "transit_stock_count",
                    "return_from_customer_stock_count",
                    "raw_payload",
                    "_row_hash",
                ],
                ["snapshot_date", "sku", "warehouse_id"],
                stock_rows,
            )

            accrual_type_rows = []
            for item in data["accrual_types"]:
                raw_payload = item
                accrual_type_rows.append(
                    (
                        _ozon_int(item.get("type_id")),
                        item.get("name"),
                        item.get("description"),
                        *_ozon_row(raw_payload),
                    )
                )
            counts["ozon_accrual_types"] = _upsert_ozon_rows(
                cursor,
                "ozon_accrual_types",
                ["type_id", "name", "description", "raw_payload", "_row_hash"],
                ["type_id"],
                accrual_type_rows,
            )

            if data["accrual_postings"]:
                accrual_posting_rows = []
                for posting in data["accrual_postings"]:
                    posting_number = posting.get("posting_number")
                    for item in posting.get("accruals", []):
                        raw_payload = item
                        accrual_posting_rows.append(
                            (
                                posting_number,
                                _ozon_date(item.get("accrual_date")),
                                _ozon_int(item.get("type_id")),
                                _ozon_int(item.get("sku")),
                                _ozon_int(item.get("quantity")),
                                _ozon_decimal(item.get("accrued")),
                                _ozon_currency(item.get("accrued")),
                                _ozon_decimal(item.get("seller_price")),
                                _ozon_currency(item.get("seller_price")),
                                *_ozon_row(raw_payload),
                            )
                        )
                counts["ozon_accrual_postings"] = _upsert_ozon_rows(
                    cursor,
                    "ozon_accrual_postings",
                    [
                        "posting_number",
                        "accrual_date",
                        "type_id",
                        "sku",
                        "quantity",
                        "accrued_amount",
                        "accrued_currency",
                        "seller_price",
                        "seller_price_currency",
                        "raw_payload",
                        "_row_hash",
                    ],
                    ["posting_number", "accrual_date", "type_id", "sku"],
                    accrual_posting_rows,
                )
            else:
                counts["ozon_accrual_postings"] = 0

            counts["ozon_accrual_by_day"] = _upsert_ozon_rows(
                cursor,
                "ozon_accrual_by_day",
                [
                    "accrual_id",
                    "fee_key",
                    "fee_kind",
                    "fee_index",
                    "accrual_date",
                    "unit_number",
                    "accrued_category",
                    "posting_number",
                    "type_id",
                    "sku",
                    "quantity",
                    "accrued_amount",
                    "accrued_currency",
                    "total_amount",
                    "total_currency",
                    "raw_payload",
                    "_row_hash",
                ],
                ["accrual_id", "fee_key"],
                _ozon_accrual_by_day_rows(data["accrual_by_day"]),
            )

            if data["funnel"]:
                funnel_rows = []
                for wrapped in data["funnel"]:
                    item = wrapped["payload"]
                    metrics_names = wrapped["metrics"]
                    dimensions = item.get("dimensions", [])
                    funnel_date = _ozon_date(
                        dimensions[0].get("id") if dimensions else None
                    )
                    sku = _ozon_int(
                        dimensions[1].get("id")
                        if len(dimensions) > 1
                        else None
                    )
                    product_name = (
                        dimensions[1].get("name")
                        if len(dimensions) > 1
                        else None
                    )
                    metric_values = item.get("metrics", [])
                    metric_map = dict(zip(metrics_names, metric_values))
                    raw_payload = item
                    funnel_rows.append(
                        (
                            funnel_date,
                            sku,
                            product_name,
                            _ozon_int(metric_map.get("ordered_units")),
                            *_ozon_row(raw_payload),
                        )
                    )
                counts["ozon_analytics_funnel"] = _upsert_ozon_rows(
                    cursor,
                    "ozon_analytics_funnel",
                    [
                        "funnel_date",
                        "sku",
                        "product_name",
                        "ordered_units",
                        "raw_payload",
                        "_row_hash",
                    ],
                    ["funnel_date", "sku"],
                    funnel_rows,
                )
            else:
                counts["ozon_analytics_funnel"] = 0

            campaign_rows = []
            for item in data["campaigns"]:
                raw_payload = item
                campaign_rows.append(
                    (
                        _ozon_int(item.get("id")),
                        item.get("title"),
                        item.get("state"),
                        item.get("advObjectType"),
                        _ozon_date(item.get("fromDate")),
                        _ozon_date(item.get("toDate")),
                        _ozon_decimal(item.get("dailyBudget")),
                        _ozon_decimal(item.get("budget")),
                        item.get("PaymentType"),
                        _ozon_datetime(item.get("createdAt")),
                        _ozon_datetime(item.get("updatedAt")),
                        *_ozon_row(raw_payload),
                    )
                )
            counts["ozon_advert_campaigns"] = _upsert_ozon_rows(
                cursor,
                "ozon_advert_campaigns",
                [
                    "campaign_id",
                    "title",
                    "state",
                    "adv_object_type",
                    "from_date",
                    "to_date",
                    "daily_budget",
                    "budget",
                    "payment_type",
                    "created_at",
                    "updated_at",
                    "raw_payload",
                    "_row_hash",
                ],
                ["campaign_id"],
                campaign_rows,
            )

            # Сейчас у селлера в основном используется «Оплата за заказ»:
            # расходы рекламы учитываются в ozon_accrual_by_day, а в кабинете
            # уже появляются новые кампании (108 → 110). Поэтому шаг 10/10
            # управляется флагом OZON_LOAD_ADVERT_STATS и изолирован в try/except,
            # чтобы зависание очереди Performance API не блокировало пересборку
            # core и mart. При OZON_LOAD_ADVERT_STATS=true штатно загружается
            # статистика в staging.ozon_advert_stats.
            advert_stats_succeeded = False
            if not load_advert_stats:
                data["advert_stats"] = []
                log.info(
                    "Выгрузка Ozon 10/10: advert_stats — пропущено "
                    "(OZON_LOAD_ADVERT_STATS=false)"
                )
            else:
                period_from = _ozon_date(data["period"]["date_from"])
                period_to = _ozon_date(data["period"]["date_to"])
                selected_campaigns = client.filter_campaigns(
                    data["campaigns"], period_from, period_to
                )
                if not selected_campaigns:
                    data["advert_stats"] = []
                    log.info(
                        "Выгрузка Ozon 10/10: advert_stats — пропущено "
                        "(нет активных кампаний для отчёта за период)"
                    )
                else:
                    try:
                        data["advert_stats"] = client.fetch_advert_stats(
                            selected_campaigns, period_from, period_to
                        )
                        advert_stats_succeeded = True
                    except Exception as exc:
                        data["advert_stats"] = []
                        log.warning(
                            "WARNING: Выгрузка Ozon 10/10: advert_stats "
                            "завершилась с ошибкой/таймаутом (%s). "
                            "Продолжаем пайплайн и пересборку витрин.",
                            exc,
                        )

            advert_rows = []
            for item in data["advert_stats"]:
                raw_payload = item
                stat_date = _ozon_date(
                    item.get("date") or item.get("stat_date")
                )
                campaign_id = _ozon_int(
                    item.get("campaignId") or item.get("campaign_id")
                )
                sku = _ozon_int(item.get("sku") or item.get("id"))
                if stat_date is None or campaign_id is None or sku is None:
                    continue
                advert_rows.append(
                    (
                        stat_date,
                        campaign_id,
                        sku,
                        _ozon_int(item.get("views")),
                        _ozon_int(item.get("clicks")),
                        _ozon_decimal(item.get("ctr")),
                        _ozon_decimal(item.get("avgBid")),
                        _ozon_decimal(item.get("moneySpent")),
                        _ozon_int(item.get("orders")),
                        _ozon_decimal(item.get("ordersMoney")),
                        *_ozon_row(raw_payload),
                    )
                )
            counts["ozon_advert_stats"] = _upsert_ozon_rows(
                cursor,
                "ozon_advert_stats",
                [
                    "stat_date",
                    "campaign_id",
                    "sku",
                    "views",
                    "clicks",
                    "ctr",
                    "avg_bid",
                    "money_spent",
                    "orders",
                    "orders_money",
                    "raw_payload",
                    "_row_hash",
                ],
                ["stat_date", "campaign_id", "sku"],
                advert_rows,
            )
            action_rows = []
            for item in data.get("actions", []):
                action_id = item.get("id") or item.get("action_id")
                if action_id is None:
                    continue
                action_rows.append(
                    (
                        str(action_id),
                        item.get("title") or item.get("name"),
                        *_ozon_row(item),
                    )
                )
            counts["ozon_actions"] = _upsert_ozon_rows(
                cursor,
                "ozon_actions",
                ["action_id", "action_title", "raw_payload", "_row_hash"],
                ["action_id"],
                action_rows,
            )

            action_product_rows = []
            for item in data.get("action_products", []):
                action_id = item.get("action_id")
                sku = _ozon_int(item.get("id") or item.get("sku"))
                if action_id is None or sku is None:
                    continue
                action_product_rows.append(
                    (
                        str(action_id),
                        sku,
                        _ozon_decimal(item.get("price")),
                        _ozon_decimal(item.get("action_price")),
                        _ozon_decimal(item.get("max_action_price")),
                        _ozon_int(item.get("stock")),
                        *_ozon_row(item),
                    )
                )
            counts["ozon_action_products"] = _upsert_ozon_rows(
                cursor,
                "ozon_action_products",
                [
                    "action_id",
                    "sku",
                    "price",
                    "action_price",
                    "max_action_price",
                    "stock",
                    "raw_payload",
                    "_row_hash",
                ],
                ["action_id", "sku"],
                action_product_rows,
            )
            if advert_stats_succeeded:
                log.info(
                    "Выгрузка Ozon 10/10: advert_stats — успешно "
                    "(загружено строк: %s)",
                    counts["ozon_advert_stats"],
                )
        conn.commit()
        print(
            f"Ozon staging load завершён: {counts} "
            f"| TTL токена Ozon: {get_ozon_token_ttl_days()} дн."
        )
        return counts
    except Exception:
        if conn is not None:
            conn.rollback()
        raise
    finally:
        client.close()
        if conn is not None:
            conn.close()


def load_ozon_actions_to_staging():
    from scripts.ozon_client import OzonClient

    client = OzonClient()
    conn = None
    try:
        actions = client.fetch_actions()
        action_products = []
        for action in actions:
            action_id = action.get("id") or action.get("action_id")
            if action_id:
                action_products.extend(client.fetch_action_products(action_id))

        conn = get_db_connection()
        with conn.cursor() as cursor:
            action_rows = [
                (
                    str(item.get("id") or item.get("action_id")),
                    item.get("title") or item.get("name"),
                    *_ozon_row(item),
                )
                for item in actions
                if item.get("id") or item.get("action_id")
            ]
            action_counts = _upsert_ozon_rows(
                cursor,
                "ozon_actions",
                ["action_id", "action_title", "raw_payload", "_row_hash"],
                ["action_id"],
                action_rows,
            )
            product_rows = [
                (
                    str(item["action_id"]),
                    _ozon_int(item.get("id") or item.get("sku")),
                    _ozon_decimal(item.get("price")),
                    _ozon_decimal(item.get("action_price")),
                    _ozon_decimal(item.get("max_action_price")),
                    _ozon_int(item.get("stock")),
                    *_ozon_row(item),
                )
                for item in action_products
                if item.get("action_id")
                and (_ozon_int(item.get("id") or item.get("sku")) is not None)
            ]
            product_counts = _upsert_ozon_rows(
                cursor,
                "ozon_action_products",
                [
                    "action_id",
                    "sku",
                    "price",
                    "action_price",
                    "max_action_price",
                    "stock",
                    "raw_payload",
                    "_row_hash",
                ],
                ["action_id", "sku"],
                product_rows,
            )
        conn.commit()
        return {
            "ozon_actions": action_counts,
            "ozon_action_products": product_counts,
        }
    except Exception:
        if conn is not None:
            conn.rollback()
        raise
    finally:
        client.close()
        if conn is not None:
            conn.close()


def _upsert_wb_rows(cursor, table_name, columns, conflict_columns, rows):
    if not rows:
        return 0
    update_columns = [
        column
        for column in columns
        if column not in conflict_columns
        and column not in {"raw_payload", "_row_hash"}
    ]
    update_sql = ", ".join(
        f"{column} = EXCLUDED.{column}" for column in update_columns
    )
    update_sql += ", _loaded_at = CURRENT_TIMESTAMP"
    psycopg2.extras.execute_values(
        cursor,
        f"""
        INSERT INTO staging.{table_name} ({", ".join(columns)})
        VALUES %s
        ON CONFLICT ({", ".join(conflict_columns)}) DO UPDATE SET
            {update_sql}
        WHERE EXCLUDED._row_hash IS DISTINCT FROM
            staging.{table_name}._row_hash
        """,
        rows,
        page_size=500,
    )
    return len(rows)


def load_wb_actions_and_incomes_to_staging(date_from=None):
    from scripts.wb_client import (
        fetch_wb_actions,
        fetch_wb_incomes,
    )

    if date_from is None:
        date_from = os.getenv("WB_INCOMES_DATE_FROM")
    if not date_from:
        date_from = (datetime.now().date() - pd.Timedelta(days=30)).isoformat()

    promotions, details, nomenclatures = fetch_wb_actions()
    incomes = fetch_wb_incomes(date_from)

    promotion_rows = []
    for item in promotions:
        promo_id = item.get("id") or item.get("promoId") or item.get("promo_id")
        if promo_id is None:
            continue
        promotion_rows.append(
            (
                int(promo_id),
                item.get("name") or item.get("promoName") or item.get("title"),
                item.get("startDate") or item.get("start_date"),
                item.get("endDate") or item.get("end_date"),
                psycopg2.extras.Json(item),
                generate_row_hash(item),
            )
        )

    item_rows = []
    for detail in details:
        promo_id = (
            detail.get("promoId")
            or detail.get("promo_id")
            or detail.get("id")
        )
        promo_name = detail.get("promoName") or detail.get("name")
        nested = (
            detail.get("nomenclatures")
            or detail.get("items")
            or detail.get("products")
            or []
        )
        for nested_item in nested:
            nm_id = nested_item.get("nmID") or nested_item.get("nm_id")
            if promo_id is None or nm_id is None:
                continue
            item_rows.append(
                (
                    int(promo_id),
                    int(nm_id),
                    promo_name,
                    bool(nested_item.get("inAction", True)),
                    psycopg2.extras.Json(nested_item),
                    generate_row_hash(nested_item),
                )
            )
    for item in nomenclatures:
        promo_id = item.get("promoId") or item.get("promo_id")
        nm_id = item.get("nmID") or item.get("nm_id")
        if promo_id is None or nm_id is None:
            continue
        item_rows.append(
            (
                int(promo_id),
                int(nm_id),
                item.get("promoName") or item.get("promo_name"),
                bool(item.get("inAction", True)),
                psycopg2.extras.Json(item),
                generate_row_hash(item),
            )
        )

    income_rows = []
    for item in incomes:
        income_id = item.get("incomeId") or item.get("income_id")
        barcode = item.get("barcode")
        nm_id = item.get("nmId") or item.get("nm_id")
        if income_id is None or barcode is None or nm_id is None:
            continue
        income_rows.append(
            (
                int(income_id),
                item.get("date") or item.get("income_date"),
                item.get("lastChangeDate") or item.get("last_change_date"),
                str(barcode),
                int(nm_id),
                item.get("quantity"),
                item.get("warehouseName") or item.get("warehouse_name"),
                item.get("status"),
                psycopg2.extras.Json(item),
                generate_row_hash(item),
            )
        )

    conn = get_db_connection()
    try:
        with conn.cursor() as cursor:
            promotion_count = _upsert_wb_rows(
                cursor,
                "wb_promotions",
                [
                    "promo_id",
                    "promo_name",
                    "start_date",
                    "end_date",
                    "raw_payload",
                    "_row_hash",
                ],
                ["promo_id"],
                promotion_rows,
            )
            item_count = _upsert_wb_rows(
                cursor,
                "wb_promotion_items",
                [
                    "promo_id",
                    "nm_id",
                    "promo_name",
                    "in_action",
                    "raw_payload",
                    "_row_hash",
                ],
                ["promo_id", "nm_id"],
                item_rows,
            )
            income_count = _upsert_wb_rows(
                cursor,
                "wb_incomes",
                [
                    "income_id",
                    "income_date",
                    "last_change_date",
                    "barcode",
                    "nm_id",
                    "quantity",
                    "warehouse_name",
                    "status",
                    "raw_payload",
                    "_row_hash",
                ],
                ["income_id", "barcode", "nm_id"],
                income_rows,
            )
        conn.commit()
        return {
            "wb_promotions": promotion_count,
            "wb_promotion_items": item_count,
            "wb_incomes": income_count,
        }
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()
