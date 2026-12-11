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
    SELECT DISTINCT ON (TRIM(questions.question_id))
        questions.*
    FROM staging.raw_questions AS questions
    WHERE questions.question_id IS NOT NULL
      AND TRIM(questions.question_id) <> ''
    ORDER BY TRIM(questions.question_id),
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
    TRIM(questions.question_id) AS question_id,
    questions.nm_id,
    questions.imt_id,
    NULLIF(TRIM(questions.supplier_article), ''),
    NULLIF(TRIM(questions.subject_name), ''),
    NULLIF(TRIM(questions.brand_name), ''),
    NULLIF(TRIM(questions.text), ''),
    questions.created_date,
    (
        NULLIF(TRIM(questions.answer_text), '') IS NOT NULL
        OR LOWER(COALESCE(questions.state, '')) = 'answered'
    ) AS is_answered,
    NULLIF(TRIM(questions.answer_text), ''),
    NULLIF(TRIM(questions.state), '')
FROM unique_questions AS questions;

ALTER TABLE core.fct_questions OWNER TO wb_user;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE core.fct_questions TO wb_user;
