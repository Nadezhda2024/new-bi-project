-- Аналитическая витрина по артикулу WB: контент, отзывы, вопросы и коммерческие итоги.
CREATE TABLE IF NOT EXISTS mart.content_and_feedback_analysis (
    nm_id BIGINT PRIMARY KEY,
    imt_id BIGINT,
    vendor_code TEXT,
    subject_name TEXT,
    brand TEXT,
    title TEXT,
    volume_liters NUMERIC(10,3),
    photos_count INTEGER,
    has_video BOOLEAN,
    total_feedbacks BIGINT,
    avg_rating NUMERIC(4,2),
    positive_feedbacks_5 BIGINT,
    negative_feedbacks_1_3 BIGINT,
    negative_share_pct NUMERIC(8,2),
    answered_feedbacks_pct NUMERIC(8,2),
    feedbacks_nov_2026 BIGINT,
    avg_rating_nov_2026 NUMERIC(4,2),
    total_questions BIGINT,
    unanswered_questions BIGINT,
    answered_questions_pct NUMERIC(8,2),
    orders_count BIGINT,
    buyout_rate_pct NUMERIC(8,2),
    net_revenue NUMERIC(16,2),
    marginal_profit NUMERIC(16,2),
    margin_pct NUMERIC(8,2),
    abc_group CHAR(1)
);

TRUNCATE TABLE mart.content_and_feedback_analysis;

WITH feedback_metrics AS (
    SELECT
        nm_id,
        COUNT(*) AS total_feedbacks,
        ROUND(AVG(product_valuation), 2) AS avg_rating,
        COUNT(*) FILTER (WHERE product_valuation = 5) AS positive_feedbacks_5,
        COUNT(*) FILTER (WHERE product_valuation BETWEEN 1 AND 3)
            AS negative_feedbacks_1_3,
        ROUND(
            100.0 * COUNT(*) FILTER (WHERE product_valuation BETWEEN 1 AND 3)
            / NULLIF(COUNT(*), 0),
            2
        ) AS negative_share_pct,
        ROUND(
            100.0 * COUNT(*) FILTER (WHERE is_answered)
            / NULLIF(COUNT(*), 0),
            2
        ) AS answered_feedbacks_pct,
        COUNT(*) FILTER (
            WHERE created_date >= TIMESTAMPTZ '2026-11-01 00:00:00+00'
              AND created_date < TIMESTAMPTZ '2026-12-01 00:00:00+00'
        ) AS feedbacks_nov_2026,
        ROUND(
            AVG(product_valuation) FILTER (
                WHERE created_date >= TIMESTAMPTZ '2026-11-01 00:00:00+00'
                  AND created_date < TIMESTAMPTZ '2026-12-01 00:00:00+00'
            ),
            2
        ) AS avg_rating_nov_2026
    FROM core.fct_feedbacks
    WHERE nm_id IS NOT NULL
    GROUP BY nm_id
),
question_metrics AS (
    SELECT
        nm_id,
        COUNT(*) AS total_questions,
        COUNT(*) FILTER (WHERE NOT is_answered) AS unanswered_questions,
        ROUND(
            100.0 * COUNT(*) FILTER (WHERE is_answered)
            / NULLIF(COUNT(*), 0),
            2
        ) AS answered_questions_pct
    FROM core.fct_questions
    WHERE nm_id IS NOT NULL
    GROUP BY nm_id
),
commercial_metrics AS (
    SELECT
        nm_id,
        SUM(order_count) AS orders_count,
        ROUND(
            100.0 * SUM(net_buyout_count) / NULLIF(SUM(order_count), 0),
            2
        ) AS buyout_rate_pct,
        SUM(net_revenue) AS net_revenue,
        SUM(marginal_profit) AS marginal_profit,
        ROUND(
            100.0 * SUM(marginal_profit) / NULLIF(SUM(net_revenue), 0),
            2
        ) AS margin_pct,
        (
            ARRAY_AGG(
                abc_group::TEXT
                ORDER BY
                    CASE abc_group
                        WHEN 'A' THEN 1
                        WHEN 'B' THEN 2
                        ELSE 3
                    END
            )
        )[1]::CHAR(1) AS abc_group
    FROM mart.unit_economics_sku
    WHERE nm_id IS NOT NULL
    GROUP BY nm_id
)
INSERT INTO mart.content_and_feedback_analysis (
    nm_id,
    imt_id,
    vendor_code,
    subject_name,
    brand,
    title,
    volume_liters,
    photos_count,
    has_video,
    total_feedbacks,
    avg_rating,
    positive_feedbacks_5,
    negative_feedbacks_1_3,
    negative_share_pct,
    answered_feedbacks_pct,
    feedbacks_nov_2026,
    avg_rating_nov_2026,
    total_questions,
    unanswered_questions,
    answered_questions_pct,
    orders_count,
    buyout_rate_pct,
    net_revenue,
    marginal_profit,
    margin_pct,
    abc_group
)
SELECT
    cards.nm_id,
    cards.imt_id,
    cards.vendor_code,
    cards.subject_name,
    cards.brand,
    cards.title,
    cards.volume_liters,
    cards.photos_count,
    cards.has_video,
    COALESCE(feedback.total_feedbacks, 0),
    feedback.avg_rating,
    COALESCE(feedback.positive_feedbacks_5, 0),
    COALESCE(feedback.negative_feedbacks_1_3, 0),
    COALESCE(feedback.negative_share_pct, 0),
    COALESCE(feedback.answered_feedbacks_pct, 0),
    COALESCE(feedback.feedbacks_nov_2026, 0),
    feedback.avg_rating_nov_2026,
    COALESCE(question.total_questions, 0),
    COALESCE(question.unanswered_questions, 0),
    COALESCE(question.answered_questions_pct, 0),
    COALESCE(commercial.orders_count, 0),
    commercial.buyout_rate_pct,
    COALESCE(commercial.net_revenue, 0),
    COALESCE(commercial.marginal_profit, 0),
    commercial.margin_pct,
    commercial.abc_group
FROM core.dim_content_cards AS cards
LEFT JOIN feedback_metrics AS feedback ON feedback.nm_id = cards.nm_id
LEFT JOIN question_metrics AS question ON question.nm_id = cards.nm_id
LEFT JOIN commercial_metrics AS commercial ON commercial.nm_id = cards.nm_id;

ALTER TABLE mart.content_and_feedback_analysis OWNER TO wb_user;
GRANT ALL PRIVILEGES ON TABLE mart.content_and_feedback_analysis TO wb_user;
