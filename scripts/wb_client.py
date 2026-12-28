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
os.makedirs("logs", exist_ok=True)
pipeline_logger = logging.getLogger()
pipeline_logger.setLevel(logging.INFO)
pipeline_logger.handlers.clear()

file_handler = logging.FileHandler(
    os.path.join("logs", "pipeline.log"),
    mode="w",
    encoding="utf-8",
)
file_handler.setLevel(logging.INFO)

console_handler = logging.StreamHandler()
console_handler.setLevel(logging.WARNING)

formatter = logging.Formatter("%(message)s")
file_handler.setFormatter(formatter)
console_handler.setFormatter(formatter)
pipeline_logger.addHandler(file_handler)
pipeline_logger.addHandler(console_handler)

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
    
    level_map = {
        "INFO": logging.INFO,
        "WARNING": logging.WARNING,
        "ALERT": logging.WARNING,
        "ERROR": logging.ERROR,
        "CRITICAL": logging.CRITICAL,
    }
    log.log(
        level_map.get(level.upper(), logging.INFO),
        json.dumps(log_payload),
    )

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


def fetch_wb_promotions() -> list:
    if not inspect_wb_token(WB_TOKEN_CONTENT, "WB_TOKEN_CONTENT"):
        raise RuntimeError("WB_TOKEN_CONTENT не найден или некорректен")
    url = "https://dp-calendar-api.wildberries.ru/api/v1/calendar/promotions"
    response = safe_request(
        "GET",
        url,
        headers={"Authorization": WB_TOKEN_CONTENT},
        params={"allPromo": "false"},
        timeout=60,
    )
    if response.status_code != 200:
        raise RuntimeError(
            f"Ошибка загрузки WB promotions: HTTP {response.status_code}: "
            f"{response.text}"
        )
    payload = response.json()
    data = payload.get("data", payload)
    if isinstance(data, dict):
        data = data.get("promotions", data.get("items", []))
    return data if isinstance(data, list) else []


def fetch_wb_promotion_details() -> list:
    if not inspect_wb_token(WB_TOKEN_CONTENT, "WB_TOKEN_CONTENT"):
        raise RuntimeError("WB_TOKEN_CONTENT не найден или некорректен")
    url = "https://dp-calendar-api.wildberries.ru/api/v1/calendar/promotions/details"
    response = safe_request(
        "GET",
        url,
        headers={"Authorization": WB_TOKEN_CONTENT},
        params={"inAction": "true"},
        timeout=60,
    )
    if response.status_code != 200:
        raise RuntimeError(
            f"Ошибка загрузки WB promotion details: HTTP "
            f"{response.status_code}: {response.text}"
        )
    payload = response.json()
    data = payload.get("data", payload)
    if isinstance(data, dict):
        data = data.get("promotions", data.get("items", []))
    return data if isinstance(data, list) else []


def fetch_wb_promotion_nomenclatures() -> list:
    if not inspect_wb_token(WB_TOKEN_CONTENT, "WB_TOKEN_CONTENT"):
        raise RuntimeError("WB_TOKEN_CONTENT не найден или некорректен")
    url = (
        "https://dp-calendar-api.wildberries.ru/api/v1/calendar/"
        "promotions/nomenclatures"
    )
    response = safe_request(
        "GET",
        url,
        headers={"Authorization": WB_TOKEN_CONTENT},
        timeout=60,
    )
    if response.status_code != 200:
        raise RuntimeError(
            f"Ошибка загрузки WB promotion nomenclatures: HTTP "
            f"{response.status_code}: {response.text}"
        )
    payload = response.json()
    data = payload.get("data", payload)
    if isinstance(data, dict):
        data = data.get("nomenclatures", data.get("items", []))
    return data if isinstance(data, list) else []


def fetch_wb_actions() -> tuple[list, list, list]:
    """Загружает акционные эндпоинты независимо друг от друга."""
    fetchers = (
        ("promotions", fetch_wb_promotions),
        ("promotion details", fetch_wb_promotion_details),
        ("promotion nomenclatures", fetch_wb_promotion_nomenclatures),
    )
    results = []
    for endpoint_name, fetcher in fetchers:
        try:
            results.append(fetcher())
        except Exception as exc:
            log.exception("Ошибка загрузки WB %s: %s", endpoint_name, exc)
            results.append([])
    return tuple(results)


def fetch_wb_incomes(date_from: str) -> list:
    if not inspect_wb_token(WB_TOKEN_STAT, "WB_TOKEN_STATISTICS"):
        raise RuntimeError("WB_TOKEN_STATISTICS не найден или некорректен")
    url = "https://statistics-api.wildberries.ru/api/v1/supplier/incomes"
    response = safe_request(
        "GET",
        url,
        headers={"Authorization": WB_TOKEN_STAT},
        params={"dateFrom": date_from},
        timeout=120,
    )
    if response.status_code != 200:
        raise RuntimeError(
            f"Ошибка загрузки WB incomes: HTTP {response.status_code}: "
            f"{response.text}"
        )
    payload = response.json()
    return payload if isinstance(payload, list) else payload.get("data", [])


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
        rows.append(
            (
                nm_id,
                card.get("imtID"),
                card.get("nmUUID"),
                card.get("subjectID"),
                card.get("subjectName"),
                card.get("vendorCode"),
                card.get("brand"),
                card.get("title"),
                card.get("description"),
                card.get("needKiz"),
                json.dumps(card.get("photos"), ensure_ascii=False, default=str)
                if card.get("photos") is not None
                else None,
                card.get("video"),
                json.dumps(card.get("dimensions"), ensure_ascii=False, default=str)
                if card.get("dimensions") is not None
                else None,
                json.dumps(card.get("characteristics"), ensure_ascii=False, default=str)
                if card.get("characteristics") is not None
                else None,
                json.dumps(card.get("sizes"), ensure_ascii=False, default=str)
                if card.get("sizes") is not None
                else None,
                json.dumps(card.get("tags"), ensure_ascii=False, default=str)
                if card.get("tags") is not None
                else None,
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
                    nm_id, imt_id, nm_uuid, subject_id, subject_name,
                    vendor_code, brand, title, description, need_kiz, photos,
                    video, dimensions, characteristics, sizes, tags, created_at,
                    updated_at, raw_payload, _row_hash
                ) VALUES %s
                ON CONFLICT (nm_id) DO UPDATE SET
                    imt_id = EXCLUDED.imt_id,
                    nm_uuid = EXCLUDED.nm_uuid,
                    subject_id = EXCLUDED.subject_id,
                    subject_name = EXCLUDED.subject_name,
                    vendor_code = EXCLUDED.vendor_code,
                    brand = EXCLUDED.brand,
                    title = EXCLUDED.title,
                    description = EXCLUDED.description,
                    need_kiz = EXCLUDED.need_kiz,
                    photos = EXCLUDED.photos,
                    video = EXCLUDED.video,
                    dimensions = EXCLUDED.dimensions,
                    characteristics = EXCLUDED.characteristics,
                    sizes = EXCLUDED.sizes,
                    tags = EXCLUDED.tags,
                    created_at = EXCLUDED.created_at,
                    updated_at = EXCLUDED.updated_at,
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
        rows.append(
            (
                feedback_id,
                feedback.get("text"),
                feedback.get("pros"),
                feedback.get("cons"),
                feedback.get("productValuation"),
                feedback.get("createdDate"),
                json.dumps(feedback.get("answer"), ensure_ascii=False, default=str)
                if feedback.get("answer") is not None
                else None,
                feedback.get("state"),
                json.dumps(feedback.get("productDetails"), ensure_ascii=False, default=str)
                if feedback.get("productDetails") is not None
                else None,
                json.dumps(feedback.get("photoLinks"), ensure_ascii=False, default=str)
                if feedback.get("photoLinks") is not None
                else None,
                json.dumps(feedback.get("video"), ensure_ascii=False, default=str)
                if feedback.get("video") is not None
                else None,
                feedback.get("wasViewed"),
                feedback.get("userName"),
                feedback.get("matchingSize"),
                feedback.get("isAbleSupplierFeedbackValuation"),
                feedback.get("supplierFeedbackValuation"),
                feedback.get("isAbleSupplierProductValuation"),
                feedback.get("supplierProductValuation"),
                feedback.get("isAbleReturnProductOrders"),
                feedback.get("returnProductOrdersDate"),
                json.dumps(feedback.get("bables"), ensure_ascii=False, default=str)
                if feedback.get("bables") is not None
                else None,
                feedback.get("lastOrderShkId"),
                feedback.get("lastOrderCreatedAt"),
                feedback.get("color"),
                feedback.get("subjectId"),
                feedback.get("subjectName"),
                feedback.get("parentFeedbackId"),
                feedback.get("childFeedbackId"),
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
                    id, text, pros, cons, product_valuation, created_date,
                    answer, state, product_details, photo_links, video,
                    was_viewed, user_name, matching_size,
                    is_able_supplier_feedback_valuation,
                    supplier_feedback_valuation,
                    is_able_supplier_product_valuation,
                    supplier_product_valuation, is_able_return_product_orders,
                    return_product_orders_date, bables, last_order_shk_id,
                    last_order_created_at, color, subject_id, subject_name,
                    parent_feedback_id, child_feedback_id, raw_payload, _row_hash
                ) VALUES %s
                ON CONFLICT (id) DO UPDATE SET
                    text = EXCLUDED.text,
                    pros = EXCLUDED.pros,
                    cons = EXCLUDED.cons,
                    product_valuation = EXCLUDED.product_valuation,
                    created_date = EXCLUDED.created_date,
                    answer = EXCLUDED.answer,
                    state = EXCLUDED.state,
                    product_details = EXCLUDED.product_details,
                    photo_links = EXCLUDED.photo_links,
                    video = EXCLUDED.video,
                    was_viewed = EXCLUDED.was_viewed,
                    user_name = EXCLUDED.user_name,
                    matching_size = EXCLUDED.matching_size,
                    is_able_supplier_feedback_valuation = EXCLUDED.is_able_supplier_feedback_valuation,
                    supplier_feedback_valuation = EXCLUDED.supplier_feedback_valuation,
                    is_able_supplier_product_valuation = EXCLUDED.is_able_supplier_product_valuation,
                    supplier_product_valuation = EXCLUDED.supplier_product_valuation,
                    is_able_return_product_orders = EXCLUDED.is_able_return_product_orders,
                    return_product_orders_date = EXCLUDED.return_product_orders_date,
                    bables = EXCLUDED.bables,
                    last_order_shk_id = EXCLUDED.last_order_shk_id,
                    last_order_created_at = EXCLUDED.last_order_created_at,
                    color = EXCLUDED.color,
                    subject_id = EXCLUDED.subject_id,
                    subject_name = EXCLUDED.subject_name,
                    parent_feedback_id = EXCLUDED.parent_feedback_id,
                    child_feedback_id = EXCLUDED.child_feedback_id,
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
        rows.append(
            (
                question_id,
                question.get("text"),
                question.get("createdDate"),
                question.get("state"),
                json.dumps(question.get("answer"), ensure_ascii=False, default=str)
                if question.get("answer") is not None
                else None,
                json.dumps(question.get("productDetails"), ensure_ascii=False, default=str)
                if question.get("productDetails") is not None
                else None,
                question.get("wasViewed"),
                question.get("isWarned"),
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
                    id, text, created_date, state, answer, product_details,
                    was_viewed, is_warned, raw_payload, _row_hash
                ) VALUES %s
                ON CONFLICT (id) DO UPDATE SET
                    text = EXCLUDED.text,
                    created_date = EXCLUDED.created_date,
                    state = EXCLUDED.state,
                    answer = EXCLUDED.answer,
                    product_details = EXCLUDED.product_details,
                    was_viewed = EXCLUDED.was_viewed,
                    is_warned = EXCLUDED.is_warned,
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


def load_raw_sales_funnel_products(period_start: str, period_end: str) -> int:
    """Загружает сырую аналитику воронки продаж WB с пагинацией по offset."""
    if not inspect_wb_token(WB_TOKEN_ANALYTICS, "WB_TOKEN_ANALYTICS"):
        raise ValueError("Префлай-валидация токена аналитики провалена.")

    url = "https://seller-analytics-api.wildberries.ru/api/analytics/v3/sales-funnel/products"
    headers = {"Authorization": WB_TOKEN_ANALYTICS, "Content-Type": "application/json"}
    limit = 1000
    offset = 0
    rows = []

    while True:
        payload = {
            "selectedPeriod": {"start": period_start, "end": period_end},
            "nmIds": [],
            "brandNames": [],
            "subjectIds": [],
            "tagIds": [],
            "skipDeletedNm": True,
            "limit": limit,
            "offset": offset,
        }
        response = safe_request(
            "POST", url, headers=headers, json_data=payload, timeout=120
        )
        if response.status_code != 200:
            raise RuntimeError(
                f"Ошибка Sales Funnel API: HTTP {response.status_code}: {response.text}"
            )

        response_data = response.json().get("data") or {}
        products = response_data.get("products") or []
        if not isinstance(products, list):
            raise RuntimeError("Некорректный формат ответа Sales Funnel API: data.products")

        for item in products:
            product = item.get("product") or {}
            selected = (
                (item.get("statistic") or {}).get("selected") or {}
            )
            stocks = product.get("stocks") or {}
            conversions = selected.get("conversions") or {}
            nm_id = product.get("nmId")
            if nm_id is None:
                raise RuntimeError("В ответе Sales Funnel API отсутствует product.nmId")

            rows.append(
                (
                    period_start,
                    period_end,
                    nm_id,
                    product.get("title"),
                    product.get("vendorCode"),
                    product.get("brandName"),
                    product.get("subjectId"),
                    product.get("subjectName"),
                    json.dumps(product.get("tags"), ensure_ascii=False, default=str)
                    if product.get("tags") is not None
                    else None,
                    product.get("productRating"),
                    product.get("feedbackRating"),
                    stocks.get("stocksWb"),
                    stocks.get("stocksMp"),
                    product.get("stocksBalanceSum"),
                    selected.get("currency"),
                    selected.get("openCount"),
                    selected.get("cartCount"),
                    selected.get("orderCount"),
                    selected.get("orderSum"),
                    selected.get("buyoutCount"),
                    selected.get("buyoutSum"),
                    selected.get("cancelCount"),
                    selected.get("cancelSum"),
                    selected.get("avgPrice"),
                    selected.get("avgOrdersCountPerDay"),
                    selected.get("shareOrderPercent"),
                    selected.get("addToWishlist"),
                    json.dumps(selected.get("timeToReady"), ensure_ascii=False, default=str)
                    if selected.get("timeToReady") is not None
                    else None,
                    selected.get("localizationPercent"),
                    json.dumps(selected.get("wbClub"), ensure_ascii=False, default=str)
                    if selected.get("wbClub") is not None
                    else None,
                    conversions.get("addToCartPercent"),
                    conversions.get("cartToOrderPercent"),
                    conversions.get("buyoutPercent"),
                    json.dumps(item, ensure_ascii=False, default=str),
                    generate_row_hash(item),
                )
            )

        has_next_page = response_data.get("isNextPage")
        if has_next_page is None:
            has_next_page = len(products) == limit
        if not has_next_page:
            break

        offset += limit
        time.sleep(21.0)

    if not rows:
        write_json_log(
            "WARNING",
            "pipeline_raw_sales_funnel_products",
            "POST",
            url,
            message="Данные воронки продаж не получены.",
        )
        return 0

    connection = get_db_connection()
    try:
        with connection.cursor() as cursor:
            psycopg2.extras.execute_values(
                cursor,
                """
                INSERT INTO staging.raw_sales_funnel_products (
                    period_start, period_end, nm_id, title, vendor_code,
                    brand_name, subject_id, subject_name, tags, product_rating,
                    feedback_rating, stocks_wb, stocks_mp, stocks_balance_sum,
                    currency, open_count, cart_count, order_count, order_sum,
                    buyout_count, buyout_sum, cancel_count, cancel_sum,
                    avg_price, avg_orders_count_per_day, share_order_percent,
                    add_to_wishlist, time_to_ready, localization_percent,
                    wb_club, add_to_cart_percent, cart_to_order_percent,
                    buyout_percent, raw_payload, _row_hash
                ) VALUES %s
                ON CONFLICT (period_start, period_end, nm_id) DO UPDATE SET
                    title = EXCLUDED.title,
                    vendor_code = EXCLUDED.vendor_code,
                    brand_name = EXCLUDED.brand_name,
                    subject_id = EXCLUDED.subject_id,
                    subject_name = EXCLUDED.subject_name,
                    tags = EXCLUDED.tags,
                    product_rating = EXCLUDED.product_rating,
                    feedback_rating = EXCLUDED.feedback_rating,
                    stocks_wb = EXCLUDED.stocks_wb,
                    stocks_mp = EXCLUDED.stocks_mp,
                    stocks_balance_sum = EXCLUDED.stocks_balance_sum,
                    currency = EXCLUDED.currency,
                    open_count = EXCLUDED.open_count,
                    cart_count = EXCLUDED.cart_count,
                    order_count = EXCLUDED.order_count,
                    order_sum = EXCLUDED.order_sum,
                    buyout_count = EXCLUDED.buyout_count,
                    buyout_sum = EXCLUDED.buyout_sum,
                    cancel_count = EXCLUDED.cancel_count,
                    cancel_sum = EXCLUDED.cancel_sum,
                    avg_price = EXCLUDED.avg_price,
                    avg_orders_count_per_day = EXCLUDED.avg_orders_count_per_day,
                    share_order_percent = EXCLUDED.share_order_percent,
                    add_to_wishlist = EXCLUDED.add_to_wishlist,
                    time_to_ready = EXCLUDED.time_to_ready,
                    localization_percent = EXCLUDED.localization_percent,
                    wb_club = EXCLUDED.wb_club,
                    add_to_cart_percent = EXCLUDED.add_to_cart_percent,
                    cart_to_order_percent = EXCLUDED.cart_to_order_percent,
                    buyout_percent = EXCLUDED.buyout_percent,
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
        "pipeline_raw_sales_funnel_products",
        "POST",
        url,
        message=f"Upsert данных воронки продаж завершен: {len(rows)} строк.",
    )
    return len(rows)


def load_raw_sales_funnel_products_history_stub(enabled: bool = False) -> int:
    """Логирует отключенную загрузку истории воронки продаж."""
    if not enabled:
        write_json_log(
            "INFO",
            "pipeline_raw_sales_funnel_products_history",
            "POST",
            "https://seller-analytics-api.wildberries.ru/api/analytics/v3/sales-funnel/products/history",
            message="Загрузка истории воронки продаж отключена.",
        )
        return 0

    write_json_log(
        "WARNING",
        "pipeline_raw_sales_funnel_products_history",
        "POST",
        "https://seller-analytics-api.wildberries.ru/api/analytics/v3/sales-funnel/products/history",
        message="Загрузка истории воронки продаж пока не реализована.",
    )
    return 0


def load_raw_advert_data(date_from: str, date_to: str) -> dict:
    """Загружает сырые данные рекламного кабинета WB в staging."""
    if not inspect_wb_token(WB_TOKEN_STAT, "WB_TOKEN_STATISTICS"):
        raise ValueError("Префлай-валидация токена статистики провалена.")

    start_date = date.fromisoformat(date_from)
    end_date = date.fromisoformat(date_to)
    if start_date > end_date:
        raise ValueError("date_from не может быть позже date_to.")

    headers = {"Authorization": WB_TOKEN_STAT}
    pipeline_id = "pipeline_raw_advert_data"
    endpoints = {
        "promotion_count": "https://advert-api.wildberries.ru/adv/v1/promotion/count",
        "adverts": "https://advert-api.wildberries.ru/api/advert/v3/adverts",
        "fullstats": "https://advert-api.wildberries.ru/api/advert/v4/fullstats",
        "positions": "https://advert-api.wildberries.ru/api/advert/v0/positions",
    }
    counts = {
        "raw_advert_promotion_count": 0,
        "raw_advert_v3_adverts": 0,
        "raw_advert_v4_fullstats": 0,
        "raw_advert_v0_positions": 0,
    }

    def upsert_rows(query: str, rows: list) -> None:
        if not rows:
            return
        connection = get_db_connection()
        try:
            with connection.cursor() as cursor:
                psycopg2.extras.execute_values(cursor, query, rows, page_size=500)
            connection.commit()
        except Exception:
            connection.rollback()
            raise
        finally:
            connection.close()

    def response_records(payload, key: str = None) -> list:
        if isinstance(payload, list):
            return payload
        if isinstance(payload, dict):
            records = payload.get(key) if key else None
            if records is None:
                records = payload.get("data")
            if isinstance(records, list):
                return records
            if isinstance(records, dict) and isinstance(records.get(key or "rows"), list):
                return records.get(key or "rows")
        raise RuntimeError(f"Некорректный формат ответа рекламного API ({key or 'list'}).")

    def api_value(record: dict, *keys, default=None):
        for key in keys:
            value = record.get(key)
            if value is not None:
                return value
        return default

    def json_value(value):
        return json.dumps(value, ensure_ascii=False, default=str) if value is not None else None

    def request_json(url: str, params: dict = None, max_retries: int = 4):
        response = safe_request(
            "GET",
            url,
            headers=headers,
            params=params,
            timeout=120,
            max_retries=max_retries,
        )
        if response.status_code != 200:
            raise RuntimeError(
                f"Ошибка рекламного API: HTTP {response.status_code}: {response.text}"
            )
        try:
            return response.json()
        except ValueError as error:
            raise RuntimeError(f"Некорректный JSON от рекламного API: {error}") from error

    # Шаг A: список кампаний и их статусов.
    promotion_payload = request_json(endpoints["promotion_count"])
    promotion_groups = promotion_payload.get("adverts") if isinstance(promotion_payload, dict) else None
    if not isinstance(promotion_groups, list):
        raise RuntimeError("Некорректный формат promotion/count: отсутствует массив adverts.")

    promotion_rows_by_id = {}
    eligible_advert_ids = set()
    active_statuses = {4, 7, 9, 11}
    for group in promotion_groups:
        if not isinstance(group, dict):
            continue
        advert_list = group.get("advert_list") or []
        if not isinstance(advert_list, list):
            raise RuntimeError("Некорректный формат promotion/count: advert_list должен быть массивом.")
        for advert in advert_list:
            if not isinstance(advert, dict) or advert.get("advertId") is None:
                raise RuntimeError("В advert_list отсутствует advertId.")
            advert_id = int(advert["advertId"])
            status = group.get("status")
            row_payload = group
            promotion_rows_by_id[advert_id] = (
                advert_id,
                group.get("type"),
                status,
                advert.get("changeTime"),
                json_value(row_payload),
                generate_row_hash(row_payload),
            )
            if status is not None and int(status) in active_statuses:
                eligible_advert_ids.add(advert_id)

    promotion_rows = list(promotion_rows_by_id.values())
    upsert_rows(
        """
        INSERT INTO staging.raw_advert_promotion_count (
            advert_id, type, status, change_time, raw_payload, _row_hash
        ) VALUES %s
        ON CONFLICT (advert_id) DO UPDATE SET
            type = EXCLUDED.type,
            status = EXCLUDED.status,
            change_time = EXCLUDED.change_time,
            raw_payload = EXCLUDED.raw_payload,
            _row_hash = EXCLUDED._row_hash,
            _loaded_at = CURRENT_TIMESTAMP
        """,
        promotion_rows,
    )
    counts["raw_advert_promotion_count"] = len(promotion_rows)

    advert_ids = sorted(eligible_advert_ids)
    if not advert_ids:
        write_json_log(
            "INFO",
            pipeline_id,
            "GET",
            endpoints["promotion_count"],
            message="Нет рекламных кампаний с рабочими статусами для загрузки.",
        )
        return counts

    id_batches = [advert_ids[index:index + 50] for index in range(0, len(advert_ids), 50)]

    # Шаг Б: метаданные кампаний.
    advert_rows_by_id = {}
    for batch_index, batch in enumerate(id_batches):
        payload = request_json(endpoints["adverts"], {"ids": ",".join(map(str, batch))})
        records = response_records(payload, "adverts")
        for advert in records:
            if not isinstance(advert, dict):
                raise RuntimeError("Некорректная запись в ответе advert/v3/adverts.")
            advert_id_raw = (
                advert.get("advertId")
                if advert.get("advertId") is not None
                else advert.get("id")
            )
            if advert_id_raw is None:
                raise RuntimeError("В ответе advert/v3/adverts отсутствует id кампании.")
            advert_id = int(advert_id_raw)
            advert_rows_by_id[advert_id] = (
                advert_id,
                advert.get("status"),
                api_value(advert, "paymentType", "payment_type"),
                api_value(advert, "bidType", "bid_type"),
                json_value(advert.get("settings")),
                json_value(advert.get("nms")),
                json_value(advert.get("timestamps")),
                json_value(advert),
                generate_row_hash(advert),
            )
        if batch_index < len(id_batches) - 1:
            time.sleep(1.0)

    advert_rows = list(advert_rows_by_id.values())
    upsert_rows(
        """
        INSERT INTO staging.raw_advert_v3_adverts (
            advert_id, status, payment_type, bid_type, settings, nms,
            timestamps, raw_payload, _row_hash
        ) VALUES %s
        ON CONFLICT (advert_id) DO UPDATE SET
            status = EXCLUDED.status,
            payment_type = EXCLUDED.payment_type,
            bid_type = EXCLUDED.bid_type,
            settings = EXCLUDED.settings,
            nms = EXCLUDED.nms,
            timestamps = EXCLUDED.timestamps,
            raw_payload = EXCLUDED.raw_payload,
            _row_hash = EXCLUDED._row_hash,
            _loaded_at = CURRENT_TIMESTAMP
        """,
        advert_rows,
    )
    counts["raw_advert_v3_adverts"] = len(advert_rows)

    date_windows = []
    window_start = start_date
    while window_start <= end_date:
        window_end = min(window_start + timedelta(days=30), end_date)
        date_windows.append((window_start, window_end))
        window_start = window_end + timedelta(days=1)

    # Шаг В: статистика кампаний. 21 секунда между запросами держит лимит ниже 3/мин.
    fullstats_jobs = [
        (batch, window_start, window_end)
        for window_start, window_end in date_windows
        for batch in id_batches
    ]
    fullstats_rows_by_key = {}
    for job_index, (batch, window_start, window_end) in enumerate(fullstats_jobs):
        payload = request_json(
            endpoints["fullstats"],
            {
                "advertIds": ",".join(map(str, batch)),
                "beginDate": window_start.isoformat(),
                "endDate": window_end.isoformat(),
            },
            max_retries=1,
        )
        records = response_records(payload, "rows")
        for item in records:
            if not isinstance(item, dict):
                raise RuntimeError("Некорректная запись rows в advert/v4/fullstats.")
            advert_id = api_value(item, "advertId", "advert_id")
            nm_id = api_value(item, "nmId", "nm_id")
            item_date = item.get("date")
            if advert_id is None or nm_id is None or item_date is None:
                raise RuntimeError("В строке fullstats отсутствует advertId, nmId или date.")
            placement = api_value(item, "placement") or "unknown"
            conversion_type = api_value(
                item, "conversionType", "conversion_type", default="unknown"
            ) or "unknown"
            key = (int(advert_id), int(nm_id), str(item_date)[:10], placement, conversion_type)
            fullstats_rows_by_key[key] = (
                key[0],
                key[1],
                key[2],
                placement,
                conversion_type,
                item.get("currency"),
                item.get("views"),
                item.get("clicks"),
                item.get("ctr"),
                item.get("cpc"),
                item.get("sum"),
                item.get("atbs"),
                item.get("orders"),
                item.get("cr"),
                item.get("shks"),
                api_value(item, "sumPrice", "sum_price"),
                item.get("canceled"),
                api_value(item, "avgPos", "avg_pos"),
                json_value(item),
                generate_row_hash(item),
            )
        if job_index < len(fullstats_jobs) - 1:
            time.sleep(21.0)

    fullstats_rows = list(fullstats_rows_by_key.values())
    upsert_rows(
        """
        INSERT INTO staging.raw_advert_v4_fullstats (
            advert_id, nm_id, date, placement, conversion_type, currency,
            views, clicks, ctr, cpc, sum, atbs, orders, cr, shks, sum_price,
            canceled, avg_pos, raw_payload, _row_hash
        ) VALUES %s
        ON CONFLICT (advert_id, nm_id, date, placement, conversion_type) DO UPDATE SET
            currency = EXCLUDED.currency,
            views = EXCLUDED.views,
            clicks = EXCLUDED.clicks,
            ctr = EXCLUDED.ctr,
            cpc = EXCLUDED.cpc,
            sum = EXCLUDED.sum,
            atbs = EXCLUDED.atbs,
            orders = EXCLUDED.orders,
            cr = EXCLUDED.cr,
            shks = EXCLUDED.shks,
            sum_price = EXCLUDED.sum_price,
            canceled = EXCLUDED.canceled,
            avg_pos = EXCLUDED.avg_pos,
            raw_payload = EXCLUDED.raw_payload,
            _row_hash = EXCLUDED._row_hash,
            _loaded_at = CURRENT_TIMESTAMP
        """,
        fullstats_rows,
    )
    counts["raw_advert_v4_fullstats"] = len(fullstats_rows)

    # Шаг Г: позиции кампаний.
    position_rows_by_key = {}

    position_jobs = [
        (batch, window_start, window_end)
        for window_start, window_end in date_windows
        for batch in id_batches
    ]
    for job_index, (batch, window_start, window_end) in enumerate(position_jobs):
        position_params = {
            "advertIds": ",".join(map(str, batch)),
            "beginDate": window_start.isoformat(),
            "endDate": window_end.isoformat(),
        }
        response = safe_request(
            "GET",
            endpoints["positions"],
            headers=headers,
            params=position_params,
            timeout=120,
            max_retries=4,
        )
        if response.status_code == 404:
            write_json_log(
                "WARNING",
                pipeline_id,
                "GET",
                endpoints["positions"],
                status_code=404,
                message=(
                    "Для кампаний/периода нет данных positions; "
                    f"пропуск: {window_start} .. {window_end}."
                ),
            )
        elif response.status_code != 200:
            raise RuntimeError(
                f"Ошибка advert/v0/positions: HTTP {response.status_code}: {response.text}"
            )
        else:
            try:
                positions_payload = response.json()
            except ValueError as error:
                raise RuntimeError(f"Некорректный JSON от advert/v0/positions: {error}") from error
            if not positions_payload:
                write_json_log(
                    "WARNING",
                    pipeline_id,
                    "GET",
                    endpoints["positions"],
                    message=(
                        "Пустой ответ positions; "
                        f"пропуск: {window_start} .. {window_end}."
                    ),
                )
            else:
                records = response_records(positions_payload, "rows")
                for item in records:
                    if not isinstance(item, dict):
                        raise RuntimeError("Некорректная запись rows в advert/v0/positions.")
                    advert_id = item.get("advertId")
                    nm_id = item.get("nmId")
                    item_date = item.get("date")
                    if advert_id is None or nm_id is None or item_date is None:
                        raise RuntimeError(
                            "В строке positions отсутствует advertId, nmId или date."
                        )
                    date_value = str(item_date)[:10]
                    try:
                        date.fromisoformat(date_value)
                    except ValueError as error:
                        raise RuntimeError(
                            f"Некорректная date в строке positions: {item_date}"
                        ) from error
                    advert_id = int(advert_id)
                    nm_id = int(nm_id)
                    key = (date_value, advert_id, nm_id)
                    position_rows_by_key[key] = (
                        date_value,
                        advert_id,
                        nm_id,
                        item.get("posMedian"),
                        item.get("posNoboostMedian"),
                        item.get("posMedianDiff"),
                        json_value(item.get("ranges")),
                        json_value(item),
                        generate_row_hash(item),
                    )
        if job_index < len(position_jobs) - 1:
            time.sleep(7.0)

    position_rows = list(position_rows_by_key.values())
    upsert_rows(
        """
        INSERT INTO staging.raw_advert_v0_positions (
            date, advert_id, nm_id, pos_median, pos_noboost_median,
            pos_median_diff, ranges, raw_payload, _row_hash
        ) VALUES %s
        ON CONFLICT (date, advert_id, nm_id) DO UPDATE SET
            pos_median = EXCLUDED.pos_median,
            pos_noboost_median = EXCLUDED.pos_noboost_median,
            pos_median_diff = EXCLUDED.pos_median_diff,
            ranges = EXCLUDED.ranges,
            raw_payload = EXCLUDED.raw_payload,
            _row_hash = EXCLUDED._row_hash,
            _loaded_at = CURRENT_TIMESTAMP
        """,
        position_rows,
    )
    counts["raw_advert_v0_positions"] = len(position_rows)
    return counts
