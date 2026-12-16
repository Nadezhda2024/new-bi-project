-- Очищенные факты вопросов покупателей WB.
CREATE TABLE IF NOT EXISTS core.fct_questions (
    question_id TEXT PRIMARY KEY,
    nm_id BIGINT,
    imt_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    brand_name TEXT,
    text TEXT,
    created_date TIMESTAMPTZ,
    is_answered BOOLEAN,
    answer_text TEXT,
    state TEXT
);

TRUNCATE TABLE core.fct_questions;

WITH unique_questions AS (
    SELECT DISTINCT ON (TRIM(questions.id))
        questions.*
    FROM staging.raw_questions AS questions
    WHERE questions.id IS NOT NULL
      AND TRIM(questions.id) <> ''
    ORDER BY TRIM(questions.id),
             questions.created_date DESC NULLS LAST,
             questions._loaded_at DESC NULLS LAST
)
INSERT INTO core.fct_questions (
    question_id,
    nm_id,
    imt_id,
    supplier_article,
    subject_name,
    brand_name,
    text,
    created_date,
    is_answered,
    answer_text,
    state
)
SELECT
    TRIM(questions.id) AS question_id,
    NULLIF(questions.product_details->>'nmId', '')::BIGINT,
    NULLIF(questions.product_details->>'imtId', '')::BIGINT,
    NULLIF(TRIM(questions.product_details->>'supplierArticle'), ''),
    NULLIF(TRIM(questions.product_details->>'subjectName'), ''),
    NULLIF(TRIM(questions.product_details->>'brandName'), ''),
    NULLIF(TRIM(questions.text), ''),
    questions.created_date,
    (
        NULLIF(TRIM(questions.answer->>'text'), '') IS NOT NULL
        OR LOWER(COALESCE(questions.state, '')) = 'answered'
    ) AS is_answered,
    NULLIF(TRIM(questions.answer->>'text'), ''),
    NULLIF(TRIM(questions.state), '')
FROM unique_questions AS questions;

ALTER TABLE core.fct_questions OWNER TO wb_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE core.fct_questions TO wb_user;
