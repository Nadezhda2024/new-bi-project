DROP TABLE IF EXISTS core.fct_questions CASCADE;

CREATE TABLE core.fct_questions (
    id TEXT PRIMARY KEY,
    nm_id BIGINT,
    imt_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    brand_name TEXT,
    text TEXT,
    created_date TIMESTAMPTZ,
    state TEXT,
    answer_text TEXT
);

INSERT INTO core.fct_questions (
    id, nm_id, imt_id, supplier_article, subject_name, brand_name,
    text, created_date, state, answer_text
)
SELECT
    questions.id,
    NULLIF(questions.product_details ->> 'nmId', '')::BIGINT,
    NULLIF(questions.product_details ->> 'imtId', '')::BIGINT,
    questions.product_details ->> 'supplierArticle',
    questions.product_details ->> 'subjectName',
    questions.product_details ->> 'brandName',
    questions.text,
    questions.created_date,
    questions.state,
    questions.answer ->> 'text'
FROM staging.raw_questions AS questions
ON CONFLICT (id) DO UPDATE SET
    nm_id = EXCLUDED.nm_id,
    imt_id = EXCLUDED.imt_id,
    supplier_article = EXCLUDED.supplier_article,
    subject_name = EXCLUDED.subject_name,
    brand_name = EXCLUDED.brand_name,
    text = EXCLUDED.text,
    created_date = EXCLUDED.created_date,
    state = EXCLUDED.state,
    answer_text = EXCLUDED.answer_text;
