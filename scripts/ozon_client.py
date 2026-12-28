import json
import logging
import os
import time
from datetime import date, datetime, timedelta, timezone
from email.utils import parsedate_to_datetime
from pathlib import Path

import requests
from dotenv import load_dotenv


ROOT_DIR = Path(__file__).resolve().parents[1]
load_dotenv(dotenv_path=ROOT_DIR / "scripts" / ".env")

SELLER_BASE_URL = "https://api-seller.ozon.ru"
PERFORMANCE_BASE_URL = "https://api-performance.ozon.ru"

log = logging.getLogger(__name__)


class OzonAPIError(RuntimeError):
    def __init__(self, message, status_code=None, payload=None):
        super().__init__(message)
        self.status_code = status_code
        self.payload = payload

    def __str__(self):
        base = super().__str__()
        if self.status_code is not None and self.status_code >= 400:
            body = self.payload if self.payload is not None else ""
            if not isinstance(body, str):
                try:
                    body = json.dumps(body, ensure_ascii=False)
                except (TypeError, ValueError):
                    body = str(body)
            return f"{base}\nResponse body (text): {body}"
        return base


def _parse_date(value):
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value
    text = str(value)
    if (
        len(text) >= 10
        and text[2] == "."
        and text[5] == "."
    ):
        return datetime.strptime(text[:10], "%d.%m.%Y").date()
    return datetime.fromisoformat(text.replace("Z", "+00:00")).date()


def _iso_datetime(day, end=False):
    time_value = "23:59:59Z" if end else "00:00:00Z"
    return f"{day.isoformat()}T{time_value}"


def _retry_after_seconds(response, default):
    value = response.headers.get("Retry-After")
    if not value:
        return default
    try:
        return max(0.0, float(value))
    except ValueError:
        try:
            parsed = parsedate_to_datetime(value)
            if parsed.tzinfo is None:
                parsed = parsed.replace(tzinfo=timezone.utc)
            return max(0.0, (parsed - datetime.now(timezone.utc)).total_seconds())
        except (TypeError, ValueError):
            return default


def _ratelimit_reset_seconds(response):
    value = response.headers.get("Ratelimit-Reset")
    if not value:
        return 0.0
    try:
        reset = float(value)
    except ValueError:
        try:
            parsed = parsedate_to_datetime(value)
            if parsed.tzinfo is None:
                parsed = parsed.replace(tzinfo=timezone.utc)
            return max(0.0, (parsed - datetime.now(timezone.utc)).total_seconds())
        except (TypeError, ValueError):
            return 0.0
    if reset > 10_000_000:
        return max(0.0, reset - datetime.now(timezone.utc).timestamp())
    return max(0.0, reset)


class OzonClient:
    def __init__(self, session=None):
        self.session = session or requests.Session()
        self.client_id = os.getenv("OZON_CLIENT_ID")
        self.api_key = os.getenv("OZON_API_KEY")
        self.perf_client_id = os.getenv("OZON_PERF_CLIENT_ID")
        self.perf_client_secret = os.getenv("OZON_PERF_CLIENT_SECRET")
        self.lookback_days = int(os.getenv("OZON_LOOKBACK_DAYS", "14"))
        self.load_accrual_postings = os.getenv(
            "OZON_LOAD_ACCRUAL_POSTINGS", "false"
        ).strip().lower() in {"1", "true", "yes", "on"}
        self.load_funnel = os.getenv(
            "OZON_LOAD_FUNNEL", "false"
        ).strip().lower() in {"1", "true", "yes", "on"}
        self.load_advert_stats = True
        self.perf_report_timeout_sec = 120
        self._perf_token = None

        if not self.client_id or not self.api_key:
            raise OzonAPIError("OZON_CLIENT_ID и OZON_API_KEY обязательны")

    def close(self):
        self.session.close()

    def resolve_period(self, date_from=None, date_to=None):
        to_day = _parse_date(date_to) if date_to else date.today()
        from_day = (
            _parse_date(date_from)
            if date_from
            else to_day - timedelta(days=self.lookback_days)
        )
        if from_day > to_day:
            raise ValueError("date_from не может быть позже date_to")
        return from_day, to_day

    def iter_windows(self, date_from, date_to, max_days=31):
        current = date_from
        while current <= date_to:
            window_end = min(current + timedelta(days=max_days - 1), date_to)
            yield current, window_end
            current = window_end + timedelta(days=1)

    def safe_request(
        self,
        method,
        url,
        *,
        headers=None,
        params=None,
        json_data=None,
        timeout=60,
        max_retries=5,
        rate_limit_wait=0.0,
    ):
        for attempt in range(1, max_retries + 1):
            try:
                response = self.session.request(
                    method=method.upper(),
                    url=url,
                    headers=headers,
                    params=params,
                    json=json_data,
                    timeout=timeout,
                )
            except requests.RequestException as exc:
                if attempt == max_retries:
                    raise OzonAPIError(f"Сетевая ошибка Ozon: {exc}") from exc
                wait = min(2 ** attempt, 30)
                log.warning("Сетевая ошибка Ozon, повтор через %s сек: %s", wait, exc)
                time.sleep(wait)
                continue

            remaining = response.headers.get("Ratelimit-Remaining")
            if remaining is not None:
                try:
                    if float(remaining) == 0:
                        reset_wait = _ratelimit_reset_seconds(response)
                        if reset_wait > 0:
                            log.warning(
                                "Лимит Ozon исчерпан, пауза до сброса %.2f сек: %s",
                                reset_wait,
                                url,
                            )
                            time.sleep(reset_wait)
                except ValueError:
                    pass

            if response.status_code == 429:
                wait = max(
                    _retry_after_seconds(response, 3.0),
                    2.0 * attempt,
                    rate_limit_wait,
                )
                log.warning("Ozon HTTP 429, повтор через %.2f сек: %s", wait, url)
                if attempt < max_retries:
                    time.sleep(wait)
                    continue

            if 500 <= response.status_code < 600:
                wait = min(2 ** attempt, 30)
                log.warning(
                    "Ozon HTTP %s, повтор через %s сек",
                    response.status_code,
                    wait,
                )
                if attempt < max_retries:
                    time.sleep(wait)
                    continue

            if response.status_code >= 400:
                try:
                    payload = response.json()
                except ValueError:
                    payload = response.text
                raise OzonAPIError(
                    f"Ozon HTTP {response.status_code}: {url}",
                    status_code=response.status_code,
                    payload=payload,
                )
            return response

        raise OzonAPIError("Превышено число попыток запроса Ozon")

    def _seller_request(
        self,
        path,
        payload,
        max_retries=5,
        rate_limit_wait=0.0,
    ):
        response = self.safe_request(
            "POST",
            f"{SELLER_BASE_URL}{path}",
            headers={
                "Client-Id": self.client_id,
                "Api-Key": self.api_key,
                "Content-Type": "application/json",
            },
            json_data=payload,
            max_retries=max_retries,
            rate_limit_wait=rate_limit_wait,
        )
        return response.json()

    def _perf_headers(self):
        if not self.perf_client_id or not self.perf_client_secret:
            raise OzonAPIError(
                "OZON_PERF_CLIENT_ID и OZON_PERF_CLIENT_SECRET обязательны"
            )
        if not self._perf_token:
            response = self.safe_request(
                "POST",
                f"{PERFORMANCE_BASE_URL}/api/client/token",
                headers={"Content-Type": "application/json"},
                json_data={
                    "client_id": self.perf_client_id,
                    "client_secret": self.perf_client_secret,
                    "grant_type": "client_credentials",
                },
            )
            self._perf_token = response.json()["access_token"]
        return {
            "Authorization": f"Bearer {self._perf_token}",
            "Client-Id": self.perf_client_id,
            "Content-Type": "application/json",
        }

    def fetch_products(self):
        ids = []
        last_id = ""
        while True:
            payload = {"filter": {"visibility": "ALL"}, "limit": 1000, "last_id": last_id}
            response = self._seller_request("/v3/product/list", payload)
            result = response.get("result", {})
            items = result.get("items", []) if isinstance(result, dict) else []
            ids.extend(
                item.get("product_id")
                for item in items
                if item.get("product_id") is not None
            )
            last_id = result.get("last_id", "") if isinstance(result, dict) else ""
            if not items or not last_id:
                break

        products = []
        for offset in range(0, len(ids), 100):
            batch = ids[offset : offset + 100]
            response = self._seller_request(
                "/v3/product/info/list",
                {"product_id": batch, "offer_id": [], "sku": []},
            )
            items = response.get("items")
            if items is None and isinstance(response.get("result"), dict):
                items = response["result"].get("items", [])
            products.extend(items if isinstance(items, list) else [])
        return products

    def fetch_product_attributes(self, product_ids):
        rows = []
        clean_ids = list(dict.fromkeys(int(product_id) for product_id in product_ids if product_id))
        for offset in range(0, len(clean_ids), 100):
            batch = clean_ids[offset : offset + 100]
            response = self._seller_request(
                "/v4/product/info/attributes",
                {
                    "filter": {
                        "product_id": batch,
                        "visibility": "ALL",
                    },
                    "limit": 100,
                },
            )
            result = response.get("result", [])
            items = result if isinstance(result, list) else []
            rows.extend(items)
        return rows

    def fetch_product_ratings(self, skus):
        rows = []
        clean_skus = list(dict.fromkeys(int(sku) for sku in skus if sku))
        for offset in range(0, len(clean_skus), 100):
            batch = clean_skus[offset : offset + 100]
            response = self._seller_request(
                "/v1/product/rating-by-sku",
                {"skus": batch},
            )
            products = response.get("products", [])
            rows.extend(products if isinstance(products, list) else [])
        return rows

    def fetch_postings(self, date_from=None, date_to=None):
        from_day, to_day = self.resolve_period(date_from, date_to)
        output = {"fbo": [], "fbs": []}
        for window_from, window_to in self.iter_windows(from_day, to_day):
            for kind, path in (
                ("fbo", "/v3/posting/fbo/list"),
                ("fbs", "/v4/posting/fbs/list"),
            ):
                cursor = ""
                while True:
                    payload = {
                        "filter": {
                            "since": _iso_datetime(window_from),
                            "to": _iso_datetime(window_to, end=True),
                        },
                        "limit": 100,
                        "with": {"analytics_data": True, "financial_data": True},
                    }
                    if cursor:
                        payload["cursor"] = cursor
                    response = self._seller_request(path, payload)
                    postings = response.get("postings")
                    has_next = response.get("has_next", False)
                    next_cursor = response.get("cursor", "")
                    if postings is None and isinstance(response.get("result"), dict):
                        res = response["result"]
                        postings = res.get("postings", [])
                        has_next = res.get("has_next", False)
                        next_cursor = res.get("cursor", "")
                    output[kind].extend(postings or [])
                    if not has_next or not next_cursor or next_cursor == cursor:
                        break
                    cursor = next_cursor
        return output

    def fetch_stocks(self, skus):
        rows = []
        clean_skus = [int(s) for s in set(skus) if s]
        for offset_sku in range(0, len(clean_skus), 100):
            batch_skus = clean_skus[offset_sku : offset_sku + 100]
            offset = 0
            while True:
                response = self._seller_request(
                    "/v1/analytics/stocks",
                    {
                        "skus": batch_skus,
                        "warehouse_ids": [],
                        "limit": 1000,
                        "offset": offset,
                    },
                    max_retries=8,
                )
                items = response.get("items")
                if items is None and isinstance(response.get("result"), dict):
                    items = response["result"].get("items") or response["result"].get("rows", [])
                items = items or []
                rows.extend(items)
                if len(items) < 1000:
                    break
                offset += len(items)
            if offset_sku + 100 < len(clean_skus):
                time.sleep(1.0)
        return rows

    def fetch_accrual_types(self):
        response = self._seller_request("/v1/finance/accrual/types", {"language": "RU"})
        items = response.get("accrual_types")
        if items is None and isinstance(response.get("result"), dict):
            items = response["result"].get("accrual_types") or response["result"].get("types", [])
        if not isinstance(items, list):
            return []
        return [
            {**item, "type_id": item.get("type_id") or item.get("id")}
            for item in items
            if isinstance(item, dict)
        ]

    def fetch_accrual_postings(self, posting_numbers, date_from=None, date_to=None):
        from_day, to_day = self.resolve_period(date_from, date_to)
        rows = []
        unique_postings = list(dict.fromkeys(posting_numbers))
        for window_from, window_to in self.iter_windows(from_day, to_day):
            batch_count = (len(unique_postings) + 199) // 200
            for batch_index, offset in enumerate(
                range(0, len(unique_postings), 200), start=1
            ):
                batch = unique_postings[offset : offset + 200]
                log.info(
                    "Выгрузка начислений по отправлениям: "
                    "пачка %d/%d, posting_numbers=%d",
                    batch_index,
                    batch_count,
                    len(batch),
                )
                page = 0
                while True:
                    time.sleep(2.5)
                    response = self._seller_request(
                        "/v1/finance/accrual/postings",
                        {
                            "posting_numbers": batch,
                            "filter": {
                                "since": _iso_datetime(window_from),
                                "to": _iso_datetime(window_to, end=True),
                            },
                            "limit": 1000,
                            "offset": page,
                        },
                        max_retries=8,
                    )
                    items = response.get("posting_accruals", [])
                    rows.extend(items)
                    if len(items) < 1000:
                        break
                    page += len(items)
        return rows

    def fetch_accrual_by_day(self, date_from=None, date_to=None):
        from_day, to_day = self.resolve_period(date_from, date_to)
        rows = []
        current = from_day
        while current <= to_day:
            offset = 0
            while True:
                response = self._seller_request(
                    "/v1/finance/accrual/by-day",
                    {
                        "date": current.isoformat(),
                        "limit": 1000,
                        "offset": offset,
                    },
                )
                accruals = response.get("accruals", [])
                rows.extend(accruals)
                if len(accruals) < 1000:
                    break
                offset += len(accruals)
            if current < to_day:
                time.sleep(0.5)
            current += timedelta(days=1)
        return rows

    def _fetch_funnel_window(self, metrics, window_from, window_to):
        rows = []
        offset = 0
        while True:
            if offset > 0:
                time.sleep(61)
            try:
                response = self._seller_request(
                    "/v1/analytics/data",
                    {
                        "date_from": window_from.isoformat(),
                        "date_to": window_to.isoformat(),
                        "metrics": metrics,
                        "dimension": ["day", "sku"],
                        "filters": [],
                        "sort": [{"key": "ordered_units", "order": "DESC"}],
                        "limit": 1000,
                        "offset": offset,
                    },
                    max_retries=2,
                    rate_limit_wait=61.0,
                )
            except OzonAPIError as exc:
                if exc.status_code != 429:
                    raise
                log.warning(
                    "Лимит funnel API исчерпан после повторов, "
                    "возвращаем собранные строки: %s",
                    exc,
                )
                return rows
            result = response.get("result", {})
            data = result.get("data", []) if isinstance(result, dict) else []
            rows.extend({"payload": item, "metrics": metrics} for item in data)
            if len(data) < 1000:
                break
            offset += len(data)
        return rows

    def fetch_funnel(self, date_from=None, date_to=None):
        from_day, to_day = self.resolve_period(date_from, date_to)
        output = []
        for window_from, window_to in self.iter_windows(from_day, to_day):
            rows = self._fetch_funnel_window(
                ["ordered_units"], window_from, window_to
            )
            output.extend(rows)
        return output

    def fetch_campaigns(self):
        response = self.safe_request(
            "GET",
            f"{PERFORMANCE_BASE_URL}/api/client/campaign",
            headers=self._perf_headers(),
        )
        payload = response.json()
        return payload.get("list", []) if isinstance(payload, dict) else []

    def filter_campaigns(self, campaigns, date_from, date_to):
        selected = []
        for campaign in campaigns:
            state = campaign.get("state")
            to_date = campaign.get("toDate")
            if not to_date:
                if state not in {
                    "CAMPAIGN_STATE_RUNNING",
                    "CAMPAIGN_STATE_PAUSED",
                    "CAMPAIGN_STATE_INACTIVE",
                }:
                    continue
                try:
                    campaign_from = (
                        _parse_date(campaign.get("fromDate"))
                        if campaign.get("fromDate")
                        else date.min
                    )
                except (TypeError, ValueError):
                    continue
                if campaign_from <= date_to:
                    selected.append(campaign)
                continue
            try:
                campaign_to = _parse_date(to_date)
                campaign_from = (
                    _parse_date(campaign.get("fromDate"))
                    if campaign.get("fromDate")
                    else date.min
                )
            except (TypeError, ValueError):
                continue
            if campaign_from <= date_to and campaign_to >= date_from:
                selected.append(campaign)
        return selected

    @staticmethod
    def _uuid_from_payload(payload):
        if isinstance(payload, str):
            return payload
        if not isinstance(payload, dict):
            return None
        for key in ("UUID", "uuid", "id", "report_uuid"):
            if payload.get(key):
                return str(payload[key])
        for key in ("data", "result"):
            value = payload.get(key)
            if isinstance(value, dict):
                uuid_value = OzonClient._uuid_from_payload(value)
                if uuid_value:
                    return uuid_value
        return None

    def _wait_for_report(self, uuid_value):
        deadline = time.monotonic() + self.perf_report_timeout_sec
        while time.monotonic() < deadline:
            response = self.safe_request(
                "GET",
                f"{PERFORMANCE_BASE_URL}/api/client/statistics/{uuid_value}",
                headers=self._perf_headers(),
            )
            payload = response.json()
            state = str(
                payload.get("state") or payload.get("status") or ""
            ).upper()
            log.info(
                "Статус опроса отчёта %s: state=%s",
                uuid_value,
                state,
            )
            if state in {"OK", "SUCCESS", "DONE", "READY", "COMPLETED"}:
                return
            if state in {"FAILED", "ERROR"}:
                raise OzonAPIError(
                    f"Отчёт Performance API завершился с ошибкой: {payload}"
                )
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                break
            time.sleep(min(5, remaining))
        raise OzonAPIError("Таймаут ожидания отчёта Performance API")

    def fetch_advert_stats(self, campaigns, date_from=None, date_to=None):
        from_day, to_day = self.resolve_period(date_from, date_to)
        rows = []
        for window_from, window_to in self.iter_windows(from_day, to_day):
            selected = self.filter_campaigns(
                campaigns, window_from, window_to
            )
            log.info(
                "Кампаний рекламы: всего найдено=%d, отобрано за период=%d",
                len(campaigns),
                len(selected),
            )
            batch_count = (len(selected) + 9) // 10
            for batch_index, offset in enumerate(
                range(0, len(selected), 10), start=1
            ):
                batch = selected[offset : offset + 10]
                log.info(
                    "Батч рекламы %d/%d",
                    batch_index,
                    batch_count,
                )
                campaign_ids = [
                    str(item["id"]) for item in batch if item.get("id")
                ]
                if not campaign_ids:
                    continue
                response = self.safe_request(
                    "POST",
                    f"{PERFORMANCE_BASE_URL}/api/client/statistics/json",
                    headers=self._perf_headers(),
                    json_data={
                        "campaigns": campaign_ids,
                        "dateFrom": window_from.isoformat(),
                        "dateTo": window_to.isoformat(),
                        "groupBy": "DATE",
                    },
                )
                uuid_value = self._uuid_from_payload(response.json())
                if not uuid_value:
                    raise OzonAPIError("Performance API не вернул UUID отчёта")
                log.info("Получен UUID отчёта рекламы: %s", uuid_value)
                self._wait_for_report(uuid_value)
                report = self.safe_request(
                    "GET",
                    f"{PERFORMANCE_BASE_URL}/api/client/statistics/report",
                    headers=self._perf_headers(),
                    params={"UUID": uuid_value},
                ).json()
                if isinstance(report, list):
                    rows.extend(report)
                elif isinstance(report, dict):
                    top_level_keys = ("rows", "data", "result", "report")
                    if not any(key in report for key in top_level_keys):
                        for campaign_key, campaign_value in report.items():
                            campaign_rows = None
                            if isinstance(campaign_value, dict):
                                nested_report = campaign_value.get("report")
                                if isinstance(nested_report, dict):
                                    campaign_rows = nested_report.get("rows")
                                if campaign_rows is None:
                                    campaign_rows = campaign_value.get("rows")
                            elif isinstance(campaign_value, list):
                                campaign_rows = campaign_value
                            if isinstance(campaign_rows, list):
                                for row in campaign_rows:
                                    if isinstance(row, dict):
                                        row["campaignId"] = (
                                            row.get("campaignId") or campaign_key
                                        )
                                    rows.append(row)
                    else:
                        for key in top_level_keys:
                            value = report.get(key)
                            if isinstance(value, list):
                                rows.extend(value)
                                break
                        nested_report = report.get("report")
                        if isinstance(nested_report, dict):
                            nested_rows = nested_report.get("rows")
                            if isinstance(nested_rows, list):
                                rows.extend(nested_rows)
                if offset + 10 < len(selected):
                    time.sleep(5)
        return rows

    def fetch_actions(self):
        response = self.safe_request(
            "GET",
            f"{SELLER_BASE_URL}/v1/actions",
            headers={
                "Client-Id": self.client_id,
                "Api-Key": self.api_key,
                "Content-Type": "application/json",
            },
        )
        payload = response.json()
        result = payload.get("result", payload)
        if isinstance(result, dict):
            result = result.get("actions", result.get("items", []))
        return result if isinstance(result, list) else []

    def fetch_action_products(self, action_id):
        response = self.safe_request(
            "POST",
            f"{SELLER_BASE_URL}/v1/actions/products",
            headers={
                "Client-Id": self.client_id,
                "Api-Key": self.api_key,
                "Content-Type": "application/json",
            },
            json_data={"action_id": action_id},
        )
        payload = response.json()
        result = payload.get("result", payload)
        if isinstance(result, dict):
            result = result.get("products", result.get("items", []))
        products = result if isinstance(result, list) else []
        return [
            {**item, "action_id": action_id}
            for item in products
            if isinstance(item, dict)
        ]

    def fetch_all(self, date_from=None, date_to=None):
        from_day, to_day = self.resolve_period(date_from, date_to)
        log.info("Выгрузка Ozon 1/12: products")
        products = self.fetch_products()
        product_skus = [
            item.get("sku")
            for item in products
            if item.get("is_archived") is False and item.get("sku")
        ]
        log.info("Выгрузка Ozon 2/12: product_attributes")
        product_attributes = self.fetch_product_attributes(
            [
                item.get("id") or item.get("product_id")
                for item in products
            ]
        )
        log.info("Выгрузка Ozon 3/12: product_ratings")
        product_ratings = self.fetch_product_ratings(product_skus)
        log.info("Выгрузка Ozon 4/12: postings_fbo")
        log.info("Выгрузка Ozon 5/12: postings_fbs")
        postings = self.fetch_postings(from_day, to_day)
        posting_numbers = [
            item.get("posting_number")
            for kind in ("fbo", "fbs")
            for item in postings[kind]
            if item.get("posting_number")
        ]
        log.info("Выгрузка Ozon 6/12: stocks")
        stocks = self.fetch_stocks(product_skus)
        log.info("Выгрузка Ozon 7/12: accrual_types")
        accrual_types = self.fetch_accrual_types()
        log.info("Выгрузка Ozon 8/12: accrual_postings")
        if self.load_accrual_postings:
            accrual_postings = self.fetch_accrual_postings(
                posting_numbers, from_day, to_day
            )
        else:
            accrual_postings = []
        log.info("Выгрузка Ozon 9/12: accrual_by_day")
        accrual_by_day = self.fetch_accrual_by_day(from_day, to_day)
        log.info("Выгрузка Ozon 10/12: funnel")
        if self.load_funnel:
            funnel = self.fetch_funnel(from_day, to_day)
        else:
            funnel = []
        log.info("Выгрузка Ozon 11/12: campaigns")
        campaigns = self.fetch_campaigns()
        log.info("Выгрузка Ozon 12/12: advert_stats")
        if self.load_advert_stats:
            advert_stats = self.fetch_advert_stats(campaigns, from_day, to_day)
        else:
            advert_stats = []

        log.info("Выгрузка Ozon 13/13: actions")
        actions = self.fetch_actions()
        action_products = []
        for action in actions:
            action_id = action.get("id") or action.get("action_id")
            if action_id:
                action_products.extend(self.fetch_action_products(action_id))

        return {
            "period": {
                "date_from": from_day.isoformat(),
                "date_to": to_day.isoformat(),
            },
            "products": products,
            "product_attributes": product_attributes,
            "product_ratings": product_ratings,
            "postings_fbo": postings["fbo"],
            "postings_fbs": postings["fbs"],
            "stocks": stocks,
            "accrual_types": accrual_types,
            "accrual_postings": accrual_postings,
            "accrual_by_day": accrual_by_day,
            "funnel": funnel,
            "campaigns": campaigns,
            "advert_stats": advert_stats,
            "actions": actions,
            "action_products": action_products,
        }
