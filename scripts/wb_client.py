import os
import time
import random
import uuid
import json
import logging
import base64
import hashlib
from datetime import datetime, timezone, date, timedelta
import requests
import psycopg2
import psycopg2.extras
from dotenv import load_dotenv

# Настройка логирования в соответствии с промышленным стандартом
logging.basicConfig(level=logging.INFO, format='%(message)s')
log = logging.getLogger(__name__)

# Инициализация путей окружения
ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
dotenv_path = os.path.join(ROOT_DIR, "scripts", ".env")
load_dotenv(dotenv_path=dotenv_path)

# Загрузка токенов из конфигурации
WB_TOKEN_STAT = os.getenv("WB_TOKEN_STATISTICS")
WB_TOKEN_CONTENT = os.getenv("WB_TOKEN_CONTENT")
WB_TOKEN_ANALYTICS = os.getenv("WB_TOKEN_ANALYTICS")

def mask_token(token: str) -> str:
    """Маскирует токен для безопасности логов."""
    if not token or len(token) < 20:
        return "***hidden***"
    return f"{token[:8]}...{token[-8:]}"

def write_json_log(level: str, client_req_id: str, method: str, url: str, status_code: int = None, wb_req_id: str = None, message: str = None, error: str = None, masked_token_str: str = None) -> None:
    """Формирует строго структурированную JSON-строку лога."""
    log_payload = {
        "timestamp": datetime.now(timezone.utc).isoformat(),
        "level": level,
        "client_request_id": client_req_id,
        "method": method,
        "url": url,
        "token": masked_token_str
    }
    if status_code is not None: log_payload["status_code"] = status_code
    if wb_req_id: log_payload["wb_request_id"] = wb_req_id
    if message: log_payload["message"] = message
    if error: log_payload["error"] = error
    
    print(json.dumps(log_payload), flush=True)

def inspect_wb_token(token: str, token_name: str) -> bool:
    """Pre-flight проверка TTL токена."""
    if not token:
        write_json_log("ERROR", "pre-flight", "NONE", "NONE", message=f"Токен {token_name} отсутствует в конфигурации")
        return False
    try:
        parts = token.split('.')
        if len(parts) != 3:
            write_json_log("ERROR", "pre-flight", "NONE", "NONE", message=f"Неверный формат JWT {token_name}")
            return False
            
        payload_b64 = parts[1]
        rem = len(payload_b64) % 4
        if rem > 0:
            payload_b64 += '=' * (4 - rem)
            
        payload_bytes = base64.urlsafe_b64decode(payload_b64)
        payload_data = json.loads(payload_bytes.decode('utf-8'))
        
        exp_timestamp = payload_data.get("exp")
        if not exp_timestamp:
            write_json_log("WARNING", "pre-flight", "NONE", "NONE", message=f"В токене {token_name} отсутствует поле exp")
            return True
            
        exp_datetime = datetime.fromtimestamp(exp_timestamp, tz=timezone.utc)
        days_left = (exp_datetime - datetime.now(timezone.utc)).days
        
        if days_left <= 0:
            write_json_log("CRITICAL", "pre-flight", "NONE", "NONE", message=f"Срок действия токена {token_name} ИСТЕК")
            return False
        elif days_left <= 5:
            write_json_log("ALERT", "pre-flight", "NONE", "NONE", message=f"Токен {token_name} в зоне 120-часового карантина. Осталось дней: {days_left}")
        else:
            write_json_log("INFO", "pre-flight", "NONE", "NONE", message=f"Токен {token_name} валиден. Оставшийся TTL: {days_left} дней.")
            
        return True
    except Exception as e:
        write_json_log("ERROR", "pre-flight", "NONE", "NONE", error=str(e), message=f"Ошибка валидации токена {token_name}")
        return False

def safe_request(method: str, url: str, headers: dict = None, params: dict = None, json_data: dict = None, timeout: int = 60, max_retries: int = 4) -> requests.Response:
    """Отказоустойчивый HTTP-транспорт с адаптивным ретраем (429), обработкой 409 кодов и джиттером."""
    headers = headers.copy() if headers else {}
    client_req_id = str(uuid.uuid4())
    headers["client_request_id"] = client_req_id
    
    masked_auth = mask_token(headers.get("Authorization", ""))
    base_wait_409 = 5.0
    
    for attempt in range(1, max_retries + 1):
        try:
            resp = requests.request(method=method.upper(), url=url, headers=headers, params=params, json=json_data, timeout=timeout)
            wb_req_id = resp.headers.get("x-request-id", "unknown_wb_id")
            
            if resp.status_code not in (429, 409):
                write_json_log("INFO", client_req_id, method, url, status_code=resp.status_code, wb_req_id=wb_req_id, masked_token_str=masked_auth)
                return resp
                
            if resp.status_code == 429:
                retry_after = resp.headers.get('X-Ratelimit-Retry')
                wait_time = float(retry_after) if retry_after else 60.0
                jitter = wait_time * random.uniform(-0.25, 0.25)
                final_wait = max(0.5, wait_time + jitter)
                
                write_json_log("WARNING", client_req_id, method, url, status_code=429, wb_req_id=wb_req_id, masked_token_str=masked_auth,
                               message=f"API Rate Limit 429. Ожидание {final_wait:.2f} сек.")
                if attempt < max_retries:
                    time.sleep(final_wait)
                    continue
                break
                
            if resp.status_code == 409:
                wait_time = base_wait_409 * (2 ** (attempt - 1))
                jitter = wait_time * random.uniform(-0.25, 0.25)
                final_wait = max(1.0, wait_time + jitter)
                
                write_json_log("WARNING", client_req_id, method, url, status_code=409, wb_req_id=wb_req_id, masked_token_str=masked_auth,
                               message=f"Conflict 409. Ожидание {final_wait:.2f} сек.")
                if attempt < max_retries:
                    time.sleep(final_wait)
                    continue
                break
                
        except requests.exceptions.RequestException as e:
            wait_time = 5.0 * attempt
            write_json_log("ERROR", client_req_id, method, url, masked_token_str=masked_auth, error=str(e),
                           message=f"Сетевая ошибка. Повтор через {wait_time} сек.")
            if attempt < max_retries:
                time.sleep(wait_time)
                continue
            raise Exception(f"Запрос провален после {max_retries} попыток сетевых ошибок.")
            
    raise Exception(f"Превышено число попыток ретрая ({max_retries}). Статус ответа сервера: {resp.status_code}")

def fetch_marketplace_orders_raw() -> list:
    """1. Выгружает сырые заказы из API Статистики WB за последние 5 дней (flag=1)."""
    if not inspect_wb_token(WB_TOKEN_STAT, "WB_TOKEN_STATISTICS"):
        raise ValueError("Префлай-валидация токена статистики провалена.")
        
    headers = {"Authorization": WB_TOKEN_STAT}
    all_orders = []
    url = "https://statistics-api.wildberries.ru/api/v1/supplier/orders"
    
    start_date = date.today() - timedelta(days=5)
    end_date = date.today()
    
    current_date = start_date
    while current_date <= end_date:
        date_from_str = f"{current_date.isoformat()}T00:00:00"
        params = {"dateFrom": date_from_str, "flag": 1}
        
        resp = safe_request("GET", url, headers=headers, params=params, timeout=120)
        if resp.status_code == 400:
            write_json_log("ERROR", "pipeline_orders", "GET", url, status_code=400, message=f"Ошибка параметров 400: {resp.text}")
            break
            
        orders = resp.json()
        if isinstance(orders, list) and orders:
            all_orders.extend(orders)
            
        current_date += timedelta(days=1)
        time.sleep(1.0)
        
    return all_orders

def fetch_marketplace_sales_raw() -> list:
    """2. Выгружает продажи и возвраты из API Статистики WB за последние 5 дней (flag=1)."""
    if not inspect_wb_token(WB_TOKEN_STAT, "WB_TOKEN_STATISTICS"):
        raise ValueError("Префлай-валидация токена статистики провалена.")
        
    headers = {"Authorization": WB_TOKEN_STAT}
    all_sales = []
    url = "https://statistics-api.wildberries.ru/api/v1/supplier/sales"
    
    start_date = date.today() - timedelta(days=5)
    end_date = date.today()
    
    current_date = start_date
    while current_date <= end_date:
        date_from_str = f"{current_date.isoformat()}T00:00:00"
        params = {"dateFrom": date_from_str, "flag": 1}
        
        resp = safe_request("GET", url, headers=headers, params=params, timeout=120)
        if resp.status_code == 400:
            write_json_log("ERROR", "pipeline_sales", "GET", url, status_code=400, message=f"Ошибка параметров 400: {resp.text}")
            break
            
        sales = resp.json()
        if isinstance(sales, list) and sales:
            all_sales.extend(sales)
            
        current_date += timedelta(days=1)
        time.sleep(1.0)
        
    return all_sales

def fetch_content_products_raw() -> list:
    """3. Выгружает все карточки товаров селлера из API Контента с честной курсорной пагинацией."""
    if not inspect_wb_token(WB_TOKEN_CONTENT, "WB_TOKEN_CONTENT"):
        raise ValueError("Префлай-валидация токена контента провалена.")
        
    headers = {"Authorization": WB_TOKEN_CONTENT, "Content-Type": "application/json"}
    url = "https://content-api.wildberries.ru/content/v2/get/cards/list"
    
    all_cards = []
    cursor_updated_at = None
    cursor_nm_id = None
    
    while True:
        payload = {
            "settings": {
                "sort": {"ascending": True},
                "cursor": {"limit": 100},
                "filter": {"withPhoto": -1}
            }
        }
        if cursor_updated_at and cursor_nm_id:
            payload["settings"]["cursor"]["updatedAt"] = cursor_updated_at
            payload["settings"]["cursor"]["nmID"] = cursor_nm_id
            
        resp = safe_request("POST", url, headers=headers, json_data=payload, timeout=30)
        data = resp.json()
        
        cards = data.get("cards", [])
        if not cards:
            break
            
        all_cards.extend(cards)
        
        cursor_data = data.get("cursor", {})
        cursor_updated_at = cursor_data.get("updatedAt")
        cursor_nm_id = cursor_data.get("nmID")
        
        if len(cards) < 100 or not cursor_updated_at:
            break
            
        time.sleep(0.6)
        
    return all_cards

def fetch_analytics_wb_stocks_raw(all_nm_ids: list, all_chrt_ids: list) -> list:
    """4. Выгружает текущие остатки FBO (склады Wildberries) из API Аналитики (ограничение до 1000 позиций)."""
    if not inspect_wb_token(WB_TOKEN_ANALYTICS, "WB_TOKEN_ANALYTICS"):
        raise ValueError("Префлай-валидация токена аналитики провалена.")
        
    headers = {"Authorization": WB_TOKEN_ANALYTICS, "Content-Type": "application/json"}
    url = "https://seller-analytics-api.wildberries.ru/api/analytics/v1/stocks-report/wb-warehouses"
    
    payload = {
        "nmIds": all_nm_ids[:1000],
        "chrtIds": all_chrt_ids[:1000],
        "limit": 250000,
        "offset": 0
    }
    
    resp = safe_request("POST", url, headers=headers, json_data=payload, timeout=60)
    return resp.json().get("data", {}).get("items", [])

def fetch_analytics_seller_stocks_raw(all_nm_ids: list, all_chrt_ids: list) -> list:
    """5. Выгружает остатки на домашних складах продавца (FBS) из API Аналитики (с обработкой пустых ответов 204)."""
    if not inspect_wb_token(WB_TOKEN_ANALYTICS, "WB_TOKEN_ANALYTICS"):
        raise ValueError("Префлай-валидация токена аналитики провалена.")
        
    headers = {"Authorization": WB_TOKEN_ANALYTICS, "Content-Type": "application/json"}
    url = "https://seller-analytics-api.wildberries.ru/api/analytics/v1/stocks-report/seller-warehouses"
    
    payload = {
        "nmIds": all_nm_ids[:1000],
        "chrtIds": all_chrt_ids[:1000],
        "limit": 250000,
        "offset": 0
    }
    
    resp = safe_request("POST", url, headers=headers, json_data=payload, timeout=60)
    if resp.status_code == 204 or not resp.text.strip():
        write_json_log("WARNING", "pipeline_stocks", "POST", url, status_code=resp.status_code, message="На складах продавца FBS нет доступных остатков. Возвращаем пустой список.")
        return []
        
    try:
        return resp.json().get("data", {}).get("items", [])
    except Exception as e:
        write_json_log("ERROR", "pipeline_stocks", "POST", url, error=str(e), message="Ошибка декодирования JSON FBS-остатков")
        return []


def get_db_connection():
    """Создает подключение к базе PostgreSQL из локальной конфигурации .env."""
    db_name = os.getenv("DB_NAME", "wb_analytics")
    db_host = os.getenv("DB_HOST", "localhost")
    db_port = os.getenv("DB_PORT", "5432")
    db_user = os.getenv("DB_USER", "postgres")
    db_password = os.getenv("DB_PASSWORD")
    return psycopg2.connect(
        dbname=db_name,
        user=db_user,
        password=db_password,
        host=db_host,
        port=db_port,
    )


def generate_row_hash(payload: dict) -> str:
    """Генерирует стабильный MD5-хэш исходного объекта API."""
    return hashlib.md5(
        json.dumps(payload, sort_keys=True, ensure_ascii=False, default=str).encode("utf-8")
    ).hexdigest()


def load_raw_content_cards() -> int:
    """Выгружает карточки товаров через курсорную пагинацию и upsert в staging.raw_content_cards."""
    if not inspect_wb_token(WB_TOKEN_CONTENT, "WB_TOKEN_CONTENT"):
        raise ValueError("Префлай-валидация токена контента провалена.")

    headers = {"Authorization": WB_TOKEN_CONTENT, "Content-Type": "application/json"}
    url = "https://content-api.wildberries.ru/content/v2/get/cards/list"
    cards_by_nm_id = {}
    cursor_updated_at = None
    cursor_nm_id = None

    while True:
        payload = {
            "settings": {
                "sort": {"ascending": True},
                "cursor": {"limit": 100},
                "filter": {"withPhoto": -1},
            }
        }
        if cursor_updated_at is not None and cursor_nm_id is not None:
            payload["settings"]["cursor"]["updatedAt"] = cursor_updated_at
            payload["settings"]["cursor"]["nmID"] = cursor_nm_id

        resp = safe_request("POST", url, headers=headers, json_data=payload, timeout=60)
        if resp.status_code != 200:
            raise RuntimeError(
                f"Ошибка Content API: HTTP {resp.status_code}: {resp.text}"
            )

        data = resp.json()
        cards = data.get("cards") or []
        for card in cards:
            nm_id = card.get("nmID")
            if nm_id is not None:
                cards_by_nm_id[int(nm_id)] = card

        if not cards:
            break

        cursor = data.get("cursor") or {}
        next_updated_at = cursor.get("updatedAt")
        next_nm_id = cursor.get("nmID")
        if (
            len(cards) < 100
            or next_updated_at is None
            or next_nm_id is None
            or (
                next_updated_at == cursor_updated_at
                and next_nm_id == cursor_nm_id
            )
        ):
            break

        cursor_updated_at = next_updated_at
        cursor_nm_id = next_nm_id
        time.sleep(0.6)

    if not cards_by_nm_id:
        write_json_log(
            "WARNING",
            "pipeline_raw_content_cards",
            "POST",
            url,
            message="Карточки товаров не получены.",
        )
        return 0

    rows = []
    for nm_id, card in cards_by_nm_id.items():
        dimensions = card.get("dimensions") or {}
        length_mm = dimensions.get("length")
        width_mm = dimensions.get("width")
        height_mm = dimensions.get("height")

        def mm_to_cm(value):
            if value is None:
                return None
            try:
                return round(float(value) / 10.0, 2)
            except (TypeError, ValueError):
                return None

        length_cm = mm_to_cm(length_mm)
        width_cm = mm_to_cm(width_mm)
        height_cm = mm_to_cm(height_mm)

        try:
            volume_liters = (
                float(length_mm) * float(width_mm) * float(height_mm) / 1_000_000
                if length_mm is not None and width_mm is not None and height_mm is not None
                else None
            )
            if volume_liters is not None:
                volume_liters = round(volume_liters, 3)
        except (TypeError, ValueError):
            volume_liters = None

        photos = card.get("photos") or []
        if not isinstance(photos, list):
            photos = []
        has_video = bool(
            card.get("hasVideo")
            or card.get("video")
            or any(
                isinstance(photo, dict) and photo.get("type") in ("video", "VIDEO")
                for photo in photos
            )
        )

        rows.append(
            (
                nm_id,
                card.get("imtID"),
                card.get("vendorCode"),
                card.get("subjectID"),
                card.get("subjectName"),
                card.get("brand"),
                card.get("title"),
                card.get("description"),
                length_cm,
                width_cm,
                height_cm,
                volume_liters,
                len(photos),
                has_video,
                json.dumps(card.get("characteristics") or [], ensure_ascii=False),
                json.dumps(card.get("tags") or [], ensure_ascii=False),
                json.dumps(card.get("sizes") or [], ensure_ascii=False),
                card.get("createdAt"),
                card.get("updatedAt"),
                json.dumps(card, ensure_ascii=False, default=str),
                generate_row_hash(card),
            )
        )

    connection = get_db_connection()
    try:
        with connection.cursor() as cursor:
            psycopg2.extras.execute_values(
                cursor,
                """
                INSERT INTO staging.raw_content_cards (
                    nm_id, imt_id, vendor_code, subject_id, subject_name,
                    brand, title, description, length_cm, width_cm, height_cm,
                    volume_liters, photos_count, has_video, characteristics,
                    tags, sizes, created_at_wb, updated_at_wb, raw_payload,
                    _row_hash
                ) VALUES %s
                ON CONFLICT (nm_id) DO UPDATE SET
                    imt_id = EXCLUDED.imt_id,
                    vendor_code = EXCLUDED.vendor_code,
                    subject_id = EXCLUDED.subject_id,
                    subject_name = EXCLUDED.subject_name,
                    brand = EXCLUDED.brand,
                    title = EXCLUDED.title,
                    description = EXCLUDED.description,
                    length_cm = EXCLUDED.length_cm,
                    width_cm = EXCLUDED.width_cm,
                    height_cm = EXCLUDED.height_cm,
                    volume_liters = EXCLUDED.volume_liters,
                    photos_count = EXCLUDED.photos_count,
                    has_video = EXCLUDED.has_video,
                    characteristics = EXCLUDED.characteristics,
                    tags = EXCLUDED.tags,
                    sizes = EXCLUDED.sizes,
                    created_at_wb = EXCLUDED.created_at_wb,
                    updated_at_wb = EXCLUDED.updated_at_wb,
                    raw_payload = EXCLUDED.raw_payload,
                    _row_hash = EXCLUDED._row_hash,
                    _loaded_at = CURRENT_TIMESTAMP
                """,
                rows,
                page_size=500,
            )
        connection.commit()
    except Exception:
        connection.rollback()
        raise
    finally:
        connection.close()

    write_json_log(
        "INFO",
        "pipeline_raw_content_cards",
        "POST",
        url,
        message=f"Upsert карточек товаров завершен: {len(rows)} строк.",
    )
    return len(rows)


def load_raw_feedbacks(take: int = 100) -> int:
    """Выгружает обработанные и необработанные отзывы и upsert в staging.raw_feedbacks."""
    if not inspect_wb_token(WB_TOKEN_CONTENT, "WB_TOKEN_CONTENT"):
        raise ValueError("Префлай-валидация токена контента провалена.")

    url = "https://feedbacks-api.wildberries.ru/api/v1/feedbacks"
    headers = {"Authorization": WB_TOKEN_CONTENT}
    feedbacks_by_id = {}

    for is_answered in (True, False):
        skip = 0
        while True:
            params = {
                "isAnswered": str(is_answered).lower(),
                "take": take,
                "skip": skip,
            }
            resp = safe_request("GET", url, headers=headers, params=params, timeout=60)
            if resp.status_code != 200:
                raise RuntimeError(
                    f"Ошибка Feedbacks API: HTTP {resp.status_code}: {resp.text}"
                )

            data = resp.json() or {}
            response_data = data.get("data") or {}
            if isinstance(response_data, list):
                feedbacks = response_data
            else:
                feedbacks = response_data.get("feedbacks") or []

            if not isinstance(feedbacks, list):
                feedbacks = []

            for feedback in feedbacks:
                feedback_id = feedback.get("id")
                if feedback_id is not None:
                    feedbacks_by_id[str(feedback_id)] = feedback

            if len(feedbacks) < take:
                break
            skip += take
            time.sleep(0.5)

    if not feedbacks_by_id:
        write_json_log(
            "WARNING",
            "pipeline_raw_feedbacks",
            "GET",
            url,
            message="Отзывы не получены.",
        )
        return 0

    rows = []
    for feedback_id, feedback in feedbacks_by_id.items():
        product = feedback.get("productDetails") or {}
        answer = feedback.get("answer") or {}
        rows.append(
            (
                feedback_id,
                feedback.get("nmId") or feedback.get("nmID") or product.get("nmId") or product.get("nmID"),
                feedback.get("imtId") or feedback.get("imtID") or product.get("imtId") or product.get("imtID"),
                feedback.get("supplierArticle") or product.get("supplierArticle"),
                feedback.get("subjectName") or product.get("subjectName"),
                feedback.get("brandName") or feedback.get("brand") or product.get("brandName"),
                feedback.get("productName") or product.get("productName"),
                feedback.get("userName"),
                feedback.get("productValuation"),
                feedback.get("text"),
                feedback.get("pros"),
                feedback.get("cons"),
                json.dumps(feedback.get("bables") or [], ensure_ascii=False),
                feedback.get("wasViewed"),
                feedback.get("isAbleReturnProductOrders"),
                feedback.get("createdDate"),
                answer.get("text") if isinstance(answer, dict) else None,
                answer.get("state") if isinstance(answer, dict) else None,
                feedback.get("state"),
                json.dumps(feedback, ensure_ascii=False, default=str),
                generate_row_hash(feedback),
            )
        )

    connection = get_db_connection()
    try:
        with connection.cursor() as cursor:
            psycopg2.extras.execute_values(
                cursor,
                """
                INSERT INTO staging.raw_feedbacks (
                    feedback_id, nm_id, imt_id, supplier_article, subject_name,
                    brand_name, product_name, user_name, product_valuation, text,
                    pros, cons, bables, was_viewed, is_able_return_product_orders,
                    created_date, answer_text, answer_state, state, raw_payload,
                    _row_hash
                ) VALUES %s
                ON CONFLICT (feedback_id) DO UPDATE SET
                    nm_id = EXCLUDED.nm_id,
                    imt_id = EXCLUDED.imt_id,
                    supplier_article = EXCLUDED.supplier_article,
                    subject_name = EXCLUDED.subject_name,
                    brand_name = EXCLUDED.brand_name,
                    product_name = EXCLUDED.product_name,
                    user_name = EXCLUDED.user_name,
                    product_valuation = EXCLUDED.product_valuation,
                    text = EXCLUDED.text,
                    pros = EXCLUDED.pros,
                    cons = EXCLUDED.cons,
                    bables = EXCLUDED.bables,
                    was_viewed = EXCLUDED.was_viewed,
                    is_able_return_product_orders = EXCLUDED.is_able_return_product_orders,
                    created_date = EXCLUDED.created_date,
                    answer_text = EXCLUDED.answer_text,
                    answer_state = EXCLUDED.answer_state,
                    state = EXCLUDED.state,
                    raw_payload = EXCLUDED.raw_payload,
                    _row_hash = EXCLUDED._row_hash,
                    _loaded_at = CURRENT_TIMESTAMP
                """,
                rows,
                page_size=500,
            )
        connection.commit()
    except Exception:
        connection.rollback()
        raise
    finally:
        connection.close()

    write_json_log(
        "INFO",
        "pipeline_raw_feedbacks",
        "GET",
        url,
        message=f"Upsert отзывов завершен: {len(rows)} строк.",
    )
    return len(rows)


def load_raw_questions(take: int = 100) -> int:
    """Выгружает обработанные и необработанные вопросы и upsert в staging.raw_questions."""
    if not inspect_wb_token(WB_TOKEN_CONTENT, "WB_TOKEN_CONTENT"):
        raise ValueError("Префлай-валидация токена контента провалена.")

    url = "https://feedbacks-api.wildberries.ru/api/v1/questions"
    headers = {"Authorization": WB_TOKEN_CONTENT}
    questions_by_id = {}

    for is_answered in (True, False):
        skip = 0
        while True:
            params = {
                "isAnswered": str(is_answered).lower(),
                "take": take,
                "skip": skip,
            }
            resp = safe_request("GET", url, headers=headers, params=params, timeout=60)
            if resp.status_code != 200:
                raise RuntimeError(
                    f"Ошибка Questions API: HTTP {resp.status_code}: {resp.text}"
                )

            data = resp.json() or {}
            response_data = data.get("data") or {}
            if isinstance(response_data, list):
                questions = response_data
            else:
                questions = (
                    response_data.get("questions")
                    or response_data.get("items")
                    or []
                )

            if not isinstance(questions, list):
                questions = []

            for question in questions:
                question_id = question.get("id")
                if question_id is not None:
                    questions_by_id[str(question_id)] = question

            if len(questions) < take:
                break
            skip += take
            time.sleep(0.5)

    if not questions_by_id:
        write_json_log(
            "WARNING",
            "pipeline_raw_questions",
            "GET",
            url,
            message="Вопросы не получены.",
        )
        return 0

    rows = []
    for question_id, question in questions_by_id.items():
        product = question.get("productDetails") or {}
        answer = question.get("answer") or {}
        rows.append(
            (
                question_id,
                question.get("nmId") or question.get("nmID") or product.get("nmId") or product.get("nmID"),
                question.get("imtId") or question.get("imtID") or product.get("imtId") or product.get("imtID"),
                question.get("supplierArticle") or product.get("supplierArticle"),
                question.get("subjectName") or product.get("subjectName"),
                question.get("brandName") or question.get("brand") or product.get("brandName"),
                question.get("productName") or product.get("productName"),
                question.get("text"),
                question.get("createdDate"),
                question.get("wasViewed"),
                answer.get("text") if isinstance(answer, dict) else None,
                question.get("state"),
                json.dumps(question, ensure_ascii=False, default=str),
                generate_row_hash(question),
            )
        )

    connection = get_db_connection()
    try:
        with connection.cursor() as cursor:
            psycopg2.extras.execute_values(
                cursor,
                """
                INSERT INTO staging.raw_questions (
                    question_id, nm_id, imt_id, supplier_article, subject_name,
                    brand_name, product_name, text, created_date, was_viewed,
                    answer_text, state, raw_payload, _row_hash
                ) VALUES %s
                ON CONFLICT (question_id) DO UPDATE SET
                    nm_id = EXCLUDED.nm_id,
                    imt_id = EXCLUDED.imt_id,
                    supplier_article = EXCLUDED.supplier_article,
                    subject_name = EXCLUDED.subject_name,
                    brand_name = EXCLUDED.brand_name,
                    product_name = EXCLUDED.product_name,
                    text = EXCLUDED.text,
                    created_date = EXCLUDED.created_date,
                    was_viewed = EXCLUDED.was_viewed,
                    answer_text = EXCLUDED.answer_text,
                    state = EXCLUDED.state,
                    raw_payload = EXCLUDED.raw_payload,
                    _row_hash = EXCLUDED._row_hash,
                    _loaded_at = CURRENT_TIMESTAMP
                """,
                rows,
                page_size=500,
            )
        connection.commit()
    except Exception:
        connection.rollback()
        raise
    finally:
        connection.close()

    write_json_log(
        "INFO",
        "pipeline_raw_questions",
        "GET",
        url,
        message=f"Upsert вопросов завершен: {len(rows)} строк.",
    )
    return len(rows)
