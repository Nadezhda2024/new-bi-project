DROP VIEW IF EXISTS mart.v_all_feedbacks_daily CASCADE;
CREATE OR REPLACE VIEW mart.v_all_feedbacks_daily AS
WITH keys AS (
    SELECT
        created_date::DATE AS feedback_date,
        COALESCE(nm_id, 0) AS nm_id
    FROM core.fct_feedbacks
    WHERE created_date IS NOT NULL

    UNION

    SELECT
        created_date::DATE AS feedback_date,
        COALESCE(nm_id, 0) AS nm_id
    FROM core.fct_questions
    WHERE created_date IS NOT NULL
),
feedbacks AS (
    SELECT
        created_date::DATE AS feedback_date,
        COALESCE(nm_id, 0) AS nm_id,
        COUNT(*) AS feedbacks_count,
        SUM(product_valuation) AS valuation_sum,
        COUNT(*) FILTER (WHERE product_valuation = 5) AS stars_5_count,
        COUNT(*) FILTER (WHERE product_valuation = 4) AS stars_4_count,
        COUNT(*) FILTER (WHERE product_valuation = 3) AS stars_3_count,
        COUNT(*) FILTER (WHERE product_valuation = 2) AS stars_2_count,
        COUNT(*) FILTER (WHERE product_valuation = 1) AS stars_1_count,
        COUNT(*) FILTER (WHERE product_valuation BETWEEN 1 AND 3) AS negative_count,
        COUNT(*) FILTER (WHERE NULLIF(BTRIM(answer_text), '') IS NOT NULL) AS answered_feedbacks_count
    FROM core.fct_feedbacks
    WHERE created_date IS NOT NULL
    GROUP BY
        created_date::DATE,
        COALESCE(nm_id, 0)
),
questions AS (
    SELECT
        created_date::DATE AS feedback_date,
        COALESCE(nm_id, 0) AS nm_id,
        COUNT(*) AS questions_count,
        COUNT(*) FILTER (WHERE NULLIF(BTRIM(answer_text), '') IS NOT NULL) AS answered_questions_count
    FROM core.fct_questions
    WHERE created_date IS NOT NULL
    GROUP BY
        created_date::DATE,
        COALESCE(nm_id, 0)
)
SELECT
    'WB'::TEXT AS marketplace,
    keys.feedback_date,
    keys.nm_id::TEXT AS item_key,
    COALESCE(f.feedbacks_count, 0)::BIGINT AS feedbacks_count,
    COALESCE(f.valuation_sum, 0)::BIGINT AS valuation_sum,
    COALESCE(f.stars_5_count, 0)::BIGINT AS stars_5_count,
    COALESCE(f.stars_4_count, 0)::BIGINT AS stars_4_count,
    COALESCE(f.stars_3_count, 0)::BIGINT AS stars_3_count,
    COALESCE(f.stars_2_count, 0)::BIGINT AS stars_2_count,
    COALESCE(f.stars_1_count, 0)::BIGINT AS stars_1_count,
    COALESCE(f.negative_count, 0)::BIGINT AS negative_count,
    COALESCE(f.answered_feedbacks_count, 0)::BIGINT AS answered_feedbacks_count,
    COALESCE(q.questions_count, 0)::BIGINT AS questions_count,
    COALESCE(q.answered_questions_count, 0)::BIGINT AS answered_questions_count
FROM keys
LEFT JOIN feedbacks AS f
    ON f.feedback_date = keys.feedback_date
    AND f.nm_id = keys.nm_id
LEFT JOIN questions AS q
    ON q.feedback_date = keys.feedback_date
    AND q.nm_id = keys.nm_id;

-- При подключении Ozon Premium Plus сюда добавится второй блок через UNION ALL
-- с 'Ozon'::TEXT AS marketplace.