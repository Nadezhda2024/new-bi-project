-- Очищенные факты отзывов покупателей WB.
CREATE TABLE IF NOT EXISTS core.fct_feedbacks (
    feedback_id TEXT PRIMARY KEY,
    nm_id BIGINT,
    imt_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    brand_name TEXT,
    product_valuation INTEGER,
    text TEXT,
    pros TEXT,
    cons TEXT,
    bables JSONB,
    created_date TIMESTAMPTZ,
    is_answered BOOLEAN,
    answer_text TEXT,
    state TEXT
);

TRUNCATE TABLE core.fct_feedbacks;

WITH unique_feedbacks AS (
    SELECT DISTINCT ON (TRIM(feedbacks.id))
        feedbacks.*
    FROM staging.raw_feedbacks AS feedbacks
    WHERE feedbacks.id IS NOT NULL
      AND TRIM(feedbacks.id) <> ''
    ORDER BY TRIM(feedbacks.id),
             feedbacks.created_date DESC NULLS LAST,
             feedbacks._loaded_at DESC NULLS LAST
)
INSERT INTO core.fct_feedbacks (
    feedback_id,
    nm_id,
    imt_id,
    supplier_article,
    subject_name,
    brand_name,
    product_valuation,
    text,
    pros,
    cons,
    bables,
    created_date,
    is_answered,
    answer_text,
    state
)
SELECT
    TRIM(feedbacks.id) AS feedback_id,
    NULLIF(feedbacks.product_details->>'nmId', '')::BIGINT,
    NULLIF(feedbacks.product_details->>'imtId', '')::BIGINT,
    NULLIF(TRIM(feedbacks.product_details->>'supplierArticle'), ''),
    COALESCE(
        NULLIF(TRIM(feedbacks.subject_name), ''),
        NULLIF(TRIM(feedbacks.product_details->>'subjectName'), '')
    ),
    NULLIF(TRIM(feedbacks.product_details->>'brandName'), ''),
    feedbacks.product_valuation,
    NULLIF(TRIM(feedbacks.text), ''),
    NULLIF(TRIM(feedbacks.pros), ''),
    NULLIF(TRIM(feedbacks.cons), ''),
    CASE
        WHEN jsonb_typeof(feedbacks.bables) = 'array' THEN feedbacks.bables
        ELSE '[]'::JSONB
    END,
    feedbacks.created_date,
    (
        NULLIF(TRIM(feedbacks.answer->>'text'), '') IS NOT NULL
        OR NULLIF(TRIM(feedbacks.answer->>'state'), '') IS NOT NULL
        OR LOWER(COALESCE(feedbacks.state, '')) = 'answered'
    ) AS is_answered,
    NULLIF(TRIM(feedbacks.answer->>'text'), ''),
    NULLIF(TRIM(feedbacks.state), '')
FROM unique_feedbacks AS feedbacks;

ALTER TABLE core.fct_feedbacks OWNER TO wb_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE core.fct_feedbacks TO wb_user;
