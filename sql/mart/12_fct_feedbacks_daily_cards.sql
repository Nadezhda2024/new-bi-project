DROP TABLE IF EXISTS mart.fct_feedbacks_daily_cards CASCADE;

CREATE TABLE mart.fct_feedbacks_daily_cards (
    date DATE NOT NULL REFERENCES mart.dim_date (date_id),
    nm_id BIGINT NOT NULL REFERENCES mart.dim_cards (nm_id),
    feedbacks_count BIGINT NOT NULL,
    avg_valuation NUMERIC(6, 2),
    negative_count BIGINT NOT NULL,
    answered_feedbacks_count BIGINT NOT NULL,
    questions_count BIGINT NOT NULL,
    answered_questions_count BIGINT NOT NULL,
    PRIMARY KEY (date, nm_id)
);

TRUNCATE TABLE mart.fct_feedbacks_daily_cards CASCADE;

WITH feedback_metrics AS (
    SELECT
        created_date::DATE AS date,
        COALESCE(nm_id, 0) AS nm_id,
        COUNT(*) AS feedbacks_count,
        ROUND(AVG(product_valuation), 2) AS avg_valuation,
        COUNT(*) FILTER (WHERE product_valuation BETWEEN 1 AND 3) AS negative_count,
        COUNT(*) FILTER (WHERE NULLIF(BTRIM(answer_text), '') IS NOT NULL)
            AS answered_feedbacks_count
    FROM core.fct_feedbacks
    WHERE created_date IS NOT NULL
    GROUP BY created_date::DATE, COALESCE(nm_id, 0)
),
question_metrics AS (
    SELECT
        created_date::DATE AS date,
        COALESCE(nm_id, 0) AS nm_id,
        COUNT(*) AS questions_count,
        COUNT(*) FILTER (WHERE NULLIF(BTRIM(answer_text), '') IS NOT NULL)
            AS answered_questions_count
    FROM core.fct_questions
    WHERE created_date IS NOT NULL
    GROUP BY created_date::DATE, COALESCE(nm_id, 0)
),
daily_keys AS (
    SELECT date, nm_id FROM feedback_metrics
    UNION
    SELECT date, nm_id FROM question_metrics
)
INSERT INTO mart.fct_feedbacks_daily_cards (
    date, nm_id, feedbacks_count, avg_valuation, negative_count,
    answered_feedbacks_count, questions_count, answered_questions_count
)
SELECT
    keys.date,
    keys.nm_id,
    COALESCE(feedback.feedbacks_count, 0),
    feedback.avg_valuation,
    COALESCE(feedback.negative_count, 0),
    COALESCE(feedback.answered_feedbacks_count, 0),
    COALESCE(questions.questions_count, 0),
    COALESCE(questions.answered_questions_count, 0)
FROM daily_keys AS keys
LEFT JOIN feedback_metrics AS feedback USING (date, nm_id)
LEFT JOIN question_metrics AS questions USING (date, nm_id);
