DROP TABLE IF EXISTS core.fct_feedbacks CASCADE;

CREATE TABLE core.fct_feedbacks (
    id TEXT PRIMARY KEY,
    nm_id BIGINT,
    imt_id BIGINT,
    supplier_article TEXT,
    subject_name TEXT,
    brand_name TEXT,
    product_valuation INTEGER,
    text TEXT,
    pros TEXT,
    cons TEXT,
    created_date TIMESTAMPTZ,
    state TEXT,
    answer_text TEXT,
    color TEXT
);

INSERT INTO core.fct_feedbacks (
    id, nm_id, imt_id, supplier_article, subject_name, brand_name,
    product_valuation, text, pros, cons, created_date, state, answer_text, color
)
SELECT
    feedbacks.id,
    NULLIF(feedbacks.product_details ->> 'nmId', '')::BIGINT,
    NULLIF(feedbacks.product_details ->> 'imtId', '')::BIGINT,
    feedbacks.product_details ->> 'supplierArticle',
    feedbacks.subject_name,
    feedbacks.product_details ->> 'brandName',
    feedbacks.product_valuation,
    feedbacks.text,
    feedbacks.pros,
    feedbacks.cons,
    feedbacks.created_date,
    feedbacks.state,
    feedbacks.answer ->> 'text',
    feedbacks.color
FROM staging.raw_feedbacks AS feedbacks
ON CONFLICT (id) DO UPDATE SET
    nm_id = EXCLUDED.nm_id,
    imt_id = EXCLUDED.imt_id,
    supplier_article = EXCLUDED.supplier_article,
    subject_name = EXCLUDED.subject_name,
    brand_name = EXCLUDED.brand_name,
    product_valuation = EXCLUDED.product_valuation,
    text = EXCLUDED.text,
    pros = EXCLUDED.pros,
    cons = EXCLUDED.cons,
    created_date = EXCLUDED.created_date,
    state = EXCLUDED.state,
    answer_text = EXCLUDED.answer_text,
    color = EXCLUDED.color;
