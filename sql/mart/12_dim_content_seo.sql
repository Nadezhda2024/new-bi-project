-- Витрина аудита контента карточек и SEO-метрик.
CREATE TABLE IF NOT EXISTS mart.dim_content_seo (
    nm_id BIGINT PRIMARY KEY,
    barcode TEXT NOT NULL,
    vendor_code TEXT,
    title_length INTEGER,
    title_optimal_length BOOLEAN,
    duplicate_words_count INTEGER,
    has_stop_words BOOLEAN,
    description_length INTEGER,
    characteristics_count INTEGER,
    photos_count INTEGER,
    has_video BOOLEAN,
    avg_rating NUMERIC(4, 2),
    feedbacks_30d BIGINT,
    feedback_answer_share NUMERIC(8, 4),
    unanswered_questions BIGINT,
    available_stock BIGINT,
    median_price_30d NUMERIC(12, 2),
    content_score INTEGER
);

TRUNCATE TABLE mart.dim_content_seo;

WITH
card_skus AS (
    SELECT DISTINCT ON (cards.nm_id)
        cards.nm_id,
        COALESCE(
            NULLIF(BTRIM(products.barcode), ''),
            'NO_SKU'
        ) AS barcode,
        cards.vendor_code
    FROM core.dim_content_cards AS cards
    LEFT JOIN core.dim_products AS products
        ON products.nm_id = cards.nm_id
       AND NULLIF(BTRIM(products.barcode), '') IS NOT NULL
       AND EXISTS (
           SELECT 1
           FROM mart.dim_sku AS sku
           WHERE sku.barcode = products.barcode
       )
    ORDER BY cards.nm_id,
             CASE WHEN products.barcode IS NOT NULL THEN 0 ELSE 1 END,
             products.barcode
),
title_metrics AS (
    SELECT
        cards.nm_id,
        COALESCE(CHAR_LENGTH(BTRIM(cards.title)), 0) AS title_length,
        COALESCE(
            CHAR_LENGTH(BTRIM(cards.title)) BETWEEN 60 AND 80,
            FALSE
        ) AS title_optimal_length,
        COALESCE(
            (
                SELECT COUNT(*) - COUNT(DISTINCT words.word)
                FROM UNNEST(
                    STRING_TO_ARRAY(
                        LOWER(REGEXP_REPLACE(BTRIM(cards.title), '[^[:alpha:]А-Яа-яЁё0-9]+', ' ', 'g')),
                        ' '
                    )
                ) AS words(word)
                WHERE BTRIM(words.word) <> ''
            ),
            0
        ) AS duplicate_words_count,
        EXISTS (
            SELECT 1
            FROM UNNEST(
                STRING_TO_ARRAY(
                    LOWER(REGEXP_REPLACE(BTRIM(cards.title), '[^[:alpha:]А-Яа-яЁё0-9]+', ' ', 'g')),
                    ' '
                )
            ) AS words(word)
            CROSS JOIN UNNEST(
                ARRAY['хит', 'топ', 'акция', 'скидка', 'лучший', 'распродажа']
            ) AS stop_words(word)
            WHERE words.word = stop_words.word
        ) AS has_stop_words,
        COALESCE(CHAR_LENGTH(BTRIM(cards.description)), 0) AS description_length,
        CASE
            WHEN jsonb_typeof(cards.characteristics) = 'object'
                THEN (
                    SELECT COUNT(*)
                    FROM jsonb_each(cards.characteristics) AS characteristic
                    WHERE NULLIF(BTRIM(characteristic.value::TEXT), '') IS NOT NULL
                      AND characteristic.value::TEXT NOT IN ('""', '[]', '{}', 'null')
                )
            WHEN jsonb_typeof(cards.characteristics) = 'array'
                THEN (
                    SELECT COUNT(*)
                    FROM jsonb_array_elements(cards.characteristics) AS characteristic(value)
                    WHERE NULLIF(BTRIM(characteristic.value::TEXT), '') IS NOT NULL
                      AND characteristic.value::TEXT NOT IN ('""', '[]', '{}', 'null')
                )
            ELSE 0
        END AS characteristics_count,
        COALESCE(cards.photos_count, 0) AS photos_count,
        COALESCE(cards.has_video, FALSE) AS has_video
    FROM core.dim_content_cards AS cards
),
feedback_metrics AS (
    SELECT
        cards.nm_id,
        ROUND(AVG(feedback.product_valuation), 2) AS avg_rating,
        COUNT(feedback.feedback_id) FILTER (
            WHERE feedback.created_date >= CURRENT_TIMESTAMP - INTERVAL '30 days'
        ) AS feedbacks_30d,
        CASE
            WHEN COUNT(feedback.feedback_id) FILTER (
                WHERE feedback.created_date >= CURRENT_TIMESTAMP - INTERVAL '30 days'
            ) = 0 THEN 0
            ELSE ROUND(
                COUNT(feedback.feedback_id) FILTER (
                    WHERE feedback.created_date >= CURRENT_TIMESTAMP - INTERVAL '30 days'
                      AND feedback.is_answered
                )::NUMERIC
                / NULLIF(
                    COUNT(feedback.feedback_id) FILTER (
                        WHERE feedback.created_date >= CURRENT_TIMESTAMP - INTERVAL '30 days'
                    ),
                    0
                ),
                4
            )
        END AS feedback_answer_share
    FROM core.dim_content_cards AS cards
    LEFT JOIN core.fct_feedbacks AS feedback
        ON feedback.nm_id = cards.nm_id
    GROUP BY cards.nm_id
),
question_metrics AS (
    SELECT
        cards.nm_id,
        COUNT(question.question_id) FILTER (
            WHERE NOT COALESCE(question.is_answered, FALSE)
        ) AS unanswered_questions
    FROM core.dim_content_cards AS cards
    LEFT JOIN core.fct_questions AS question
        ON question.nm_id = cards.nm_id
    GROUP BY cards.nm_id
),
latest_stock_date AS (
    SELECT MAX(snapshot_date) AS snapshot_date
    FROM core.fct_stocks
),
stock_metrics AS (
    SELECT
        cards.nm_id,
        SUM(COALESCE(stocks.quantity, 0)) AS available_stock
    FROM core.dim_content_cards AS cards
    LEFT JOIN latest_stock_date AS latest
        ON TRUE
    LEFT JOIN core.fct_stocks AS stocks
        ON stocks.nm_id = cards.nm_id
       AND stocks.snapshot_date = latest.snapshot_date
    GROUP BY cards.nm_id
),
median_price_metrics AS (
    SELECT
        cards.nm_id,
        PERCENTILE_CONT(0.5) WITHIN GROUP (
            ORDER BY orders.finished_price
        ) AS median_price_30d
    FROM core.dim_content_cards AS cards
    LEFT JOIN mart.fct_orders AS orders
        ON orders.nm_id = cards.nm_id
       AND orders.order_date >= CURRENT_DATE - 30
       AND COALESCE(orders.is_cancel, 0) = 0
       AND orders.finished_price IS NOT NULL
    GROUP BY cards.nm_id
),
scored AS (
    SELECT
        skus.nm_id,
        skus.barcode,
        skus.vendor_code,
        titles.title_length,
        titles.title_optimal_length,
        titles.duplicate_words_count,
        titles.has_stop_words,
        titles.description_length,
        titles.characteristics_count,
        titles.photos_count,
        titles.has_video,
        feedback.avg_rating,
        COALESCE(feedback.feedbacks_30d, 0) AS feedbacks_30d,
        COALESCE(feedback.feedback_answer_share, 0) AS feedback_answer_share,
        COALESCE(question.unanswered_questions, 0) AS unanswered_questions,
        COALESCE(stock.available_stock, 0) AS available_stock,
        price.median_price_30d,
        (
            CASE WHEN titles.title_optimal_length THEN 10 ELSE 0 END
            + CASE WHEN titles.duplicate_words_count = 0 THEN 5 ELSE 0 END
            + CASE WHEN NOT titles.has_stop_words THEN 5 ELSE 0 END
            + CASE WHEN titles.description_length >= 300 THEN 10 ELSE 0 END
            + CASE WHEN titles.characteristics_count >= 5 THEN 10 ELSE 0 END
            + CASE WHEN titles.photos_count >= 5 THEN 15 ELSE 0 END
            + CASE WHEN titles.has_video THEN 10 ELSE 0 END
            + CASE WHEN COALESCE(feedback.avg_rating, 0) >= 4.0 THEN 10 ELSE 0 END
            + CASE
                WHEN COALESCE(feedback.feedback_answer_share, 0) >= 0.80 THEN 10
                ELSE 0
              END
            + CASE WHEN COALESCE(feedback.feedbacks_30d, 0) > 0 THEN 5 ELSE 0 END
            + CASE WHEN COALESCE(stock.available_stock, 0) > 0 THEN 5 ELSE 0 END
            + CASE WHEN COALESCE(question.unanswered_questions, 0) = 0 THEN 5 ELSE 0 END
        ) AS content_score
    FROM card_skus AS skus
    JOIN title_metrics AS titles
        ON titles.nm_id = skus.nm_id
    LEFT JOIN feedback_metrics AS feedback
        ON feedback.nm_id = skus.nm_id
    LEFT JOIN question_metrics AS question
        ON question.nm_id = skus.nm_id
    LEFT JOIN stock_metrics AS stock
        ON stock.nm_id = skus.nm_id
    LEFT JOIN median_price_metrics AS price
        ON price.nm_id = skus.nm_id
)
INSERT INTO mart.dim_content_seo (
    nm_id,
    barcode,
    vendor_code,
    title_length,
    title_optimal_length,
    duplicate_words_count,
    has_stop_words,
    description_length,
    characteristics_count,
    photos_count,
    has_video,
    avg_rating,
    feedbacks_30d,
    feedback_answer_share,
    unanswered_questions,
    available_stock,
    median_price_30d,
    content_score
)
SELECT
    nm_id,
    barcode,
    vendor_code,
    title_length,
    title_optimal_length,
    duplicate_words_count,
    has_stop_words,
    description_length,
    characteristics_count,
    photos_count,
    has_video,
    avg_rating,
    feedbacks_30d,
    feedback_answer_share,
    unanswered_questions,
    available_stock,
    median_price_30d,
    LEAST(100, GREATEST(0, content_score))
FROM scored;

COMMENT ON TABLE mart.dim_content_seo IS
    'Аудит SEO и качества карточек товаров Wildberries с итоговым баллом от 0 до 100.';
COMMENT ON COLUMN mart.dim_content_seo.title_optimal_length IS
    'TRUE, если длина заголовка находится в диапазоне от 60 до 80 символов.';
COMMENT ON COLUMN mart.dim_content_seo.duplicate_words_count IS
    'Количество повторов слов сверх одного уникального вхождения в заголовке.';
COMMENT ON COLUMN mart.dim_content_seo.feedback_answer_share IS
    'Доля отзывов за последние 30 дней, получивших ответ продавца.';
COMMENT ON COLUMN mart.dim_content_seo.available_stock IS
    'Сумма доступного остатка quantity на последнюю дату снимка.';
COMMENT ON COLUMN mart.dim_content_seo.median_price_30d IS
    'Медианная finished_price по незаканным заказам за последние 30 дней.';
COMMENT ON COLUMN mart.dim_content_seo.content_score IS
    'Итоговый скоринг качества карточки в диапазоне от 0 до 100.';

ALTER TABLE mart.dim_content_seo OWNER TO wb_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE mart.dim_content_seo TO wb_user;
