-- Скрипт создания таблицы сырых финансовых отчетов в схеме staging
-- Совместим с ручными Excel-отчетами (88 колонок) и актуальным WB Finance API

DROP TABLE IF EXISTS staging.raw_financial_reports CASCADE;

CREATE TABLE staging.raw_financial_reports (
    raw_id BIGSERIAL PRIMARY KEY,

    -- Шапка отчета и служебные поля (из имени файла или из WB API)
    report_id BIGINT,                          -- Номер отчета (realizationreport_id / reportId)
    report_type VARCHAR(20) NOT NULL,          -- Тип отчета: main (1 - основной) или sales (2 - по выкупам)
    date_from DATE,                            -- Дата начала отчетного периода
    date_to DATE,                              -- Дата окончания отчетного периода
    rrd_id BIGINT,                             -- Уникальный ID строки из API (для ручных файлов NULL)
    rr_dt VARCHAR(50),                         -- Дата операции (из API)
    create_dt VARCHAR(50),                     -- Дата формирования отчета (из API)
    currency_name VARCHAR(20),                 -- Валюта отчета (из API)
   source_filename VARCHAR(255),              -- Имя загруженного файла (для API NULL)
    _row_hash VARCHAR(32) NOT NULL UNIQUE,     -- MD5-хеш строки для защиты от дублей
    _loaded_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    -- 88 колонок детализации еженедельного отчета Wildberries
    row_num BIGINT,                                            -- 1. №
    gi_id VARCHAR(100),                                        -- 2. Номер поставки
    subject_name VARCHAR(255),                                 -- 3. Предмет
    nm_id BIGINT,                                              -- 4. Код номенклатуры
    brand_name VARCHAR(255),                                   -- 5. Бренд
    supplier_article VARCHAR(255),                             -- 6. Артикул поставщика
    title VARCHAR(500),                                        -- 7. Название
    tech_size VARCHAR(100),                                    -- 8. Размер
    barcode VARCHAR(100),                                      -- 9. Баркод
    doc_type_name VARCHAR(100),                                -- 10. Тип документа
    supplier_oper_name VARCHAR(255),                           -- 11. Обоснование для оплаты
    order_date VARCHAR(50),                                    -- 12. Дата заказа покупателем
    sale_date VARCHAR(50),                                     -- 13. Дата продажи
    quantity INT,                                              -- 14. Кол-во
    retail_price NUMERIC(14, 2),                               -- 15. Цена розничная
    retail_amount NUMERIC(14, 2),                              -- 16. Вайлдберриз реализовал Товар (Пр)
    sale_percent NUMERIC(8, 2),                                -- 17. Согласованный продуктовый дисконт, %
    promocode_percent NUMERIC(8, 2),                           -- 18. Промокод, %
    total_agreed_discount_percent NUMERIC(8, 2),               -- 19. Итоговая согласованная скидка, %
    retail_price_with_disc_rub NUMERIC(14, 2),                 -- 20. Цена розничная с учетом согласованной скидки
    rating_kvv_reduction_percent NUMERIC(8, 2),                -- 21. Размер снижения кВВ из-за рейтинга, %
    promo_kvv_change_percent NUMERIC(8, 2),                    -- 22. Размер изменения кВВ из-за акции, %
    platform_discounts_percent NUMERIC(8, 2),                  -- 23. Платформенные скидки, %
    commission_percent NUMERIC(8, 2),                          -- 24. Размер кВВ, %
    base_kvv_no_vat_percent NUMERIC(8, 2),                     -- 25. Размер кВВ без НДС, % Базовый
    final_kvv_no_vat_percent NUMERIC(8, 2),                    -- 26. Итоговый кВВ без НДС, %
    sales_reward_before_agent_no_vat NUMERIC(14, 2),           -- 27. Вознаграждение с продаж до вычета услуг поверенного, без НДС
    pvz_delivery_return_compensation NUMERIC(14, 2),           -- 28. Возмещение за выдачу и возврат товаров на ПВЗ
    acquiring_fee NUMERIC(14, 2),                              -- 29. Компенсация платёжных услуг/Комиссия за интеграцию платёжных сервисов
    acquiring_percent NUMERIC(8, 2),                           -- 30. Размер компенсации платёжных услуг/Комиссии за интеграцию платёжных сервисов, %
    payment_processing_type VARCHAR(255),                      -- 31. Тип платежа: компенсация платёжных услуг/Комиссия за интеграцию платёжных сервисов
    ppvz_vw NUMERIC(14, 2),                                    -- 32. Вознаграждение Вайлдберриз (ВВ), без НДС
    ppvz_vw_nds NUMERIC(14, 2),                                -- 33. НДС с Вознаграждения Вайлдберриз
    ppvz_for_pay NUMERIC(14, 2),                               -- 34. К перечислению Продавцу за реализованный Товар
    delivery_amount INT,                                       -- 35. Количество доставок
    return_amount INT,                                         -- 36. Количество возврата
    delivery_rub NUMERIC(14, 2),                               -- 37. Услуги по доставке товара покупателю
    fix_tariff_date_from VARCHAR(50),                          -- 38. Дата начала действия фиксации
    fix_tariff_date_to VARCHAR(50),                            -- 39. Дата конца действия фиксации
    paid_delivery_flag VARCHAR(100),                           -- 40. Признак услуги платной доставки
    penalty_rub NUMERIC(14, 2),                                -- 41. Общая сумма штрафов
    additional_payment NUMERIC(14, 2),                         -- 42. Корректировка Вознаграждения Вайлдберриз (ВВ)
    bonus_type_name TEXT,                                      -- 43. Виды доставок, штрафов и корректировок ВВ
    sticker_id VARCHAR(100),                                   -- 44. Стикер МП
    acquiring_bank VARCHAR(255),                               -- 45. Наименование банка-эквайера
    office_id BIGINT,                                          -- 46. Номер офиса
    office_name VARCHAR(255),                                  -- 47. Наименование офиса доставки
    partner_inn VARCHAR(50),                                   -- 48. ИНН партнера
    partner_name VARCHAR(255),                                 -- 49. Партнер
    warehouse_name VARCHAR(255),                               -- 50. Склад
    site_country VARCHAR(100),                                 -- 51. Страна
    gi_box_type_name VARCHAR(100),                             -- 52. Тип коробов
    declaration_number VARCHAR(255),                           -- 53. Номер таможенной декларации
    srid_task_number VARCHAR(100),                             -- 54. Номер сборочного задания
    kiz TEXT,                                                  -- 55. Код маркировки
    shk VARCHAR(100),                                          -- 56. ШК
    srid VARCHAR(255),                                         -- 57. Srid
    rebill_logistic_cost NUMERIC(14, 2),                       -- 58. Возмещение издержек по перемещению и операционной обработке товара
    rebill_logistic_org VARCHAR(255),                          -- 59. Организатор перевозки
    storage_fee NUMERIC(14, 2),                                -- 60. Хранение
    deduction NUMERIC(14, 2),                                  -- 61. Удержания
    acceptance_fee NUMERIC(14, 2),                             -- 62. Услуга по обработке Товара
    fixed_warehouse_coeff NUMERIC(10, 4),                      -- 63. Фиксированный коэффициент склада по поставке
    is_legal_entity VARCHAR(100),                              -- 64. Признак продажи юридическому лицу
    trbx_id VARCHAR(100),                                      -- 65. Номер короба для обработки товара
    cashbacks_discount NUMERIC(14, 2),                         -- 66. Скидка по программе софинансирования
    wibes_discount_percent NUMERIC(8, 2),                      -- 67. Скидка Wibes, %
    loyalty_discount_compensation NUMERIC(14, 2),              -- 68. Компенсация скидки по программе лояльности
    loyalty_program_fee NUMERIC(14, 2),                        -- 69. Стоимость участия в программе лояльности
    loyalty_points_deducted NUMERIC(14, 2),                    -- 70. Сумма баллов, удержанных по программе лояльности
    order_basket_id VARCHAR(100),                              -- 71. Id корзины заказа
    one_time_payout_term_change VARCHAR(100),                  -- 72. Разовое изменение срока перечисления денежных средств
    seller_promo_id VARCHAR(100),                              -- 73. Id собственной акции продавца с дополнительной скидкой
    seller_promo_discount_percent NUMERIC(8, 2),               -- 74. Размер дополнительной скидки по собственной акции продавца, %
    sale_methods_and_item_type VARCHAR(255),                   -- 75. Способы продажи и тип товара
    seller_loyalty_discount_id VARCHAR(100),                   -- 76. Уникальный идентификатор скидки лояльности от продавца
    seller_loyalty_discount_percent NUMERIC(8, 2),             -- 77. Размер скидки лояльности от продавца, %
    promocode_id VARCHAR(100),                                 -- 78. Id промокода
    promocode_discount_percent NUMERIC(8, 2),                  -- 79. Скидка за промокод, %
    substitute_article_id VARCHAR(100),                        -- 80. Id подменного артикула
    substitute_article_discount_percent NUMERIC(8, 2),         -- 81. Скидка по подменному артикулу, %
    b2b_wholesale_discount_percent NUMERIC(8, 2),              -- 82. Оптовая скидка для бизнеса, %
    buyer_inn VARCHAR(50),                                     -- 83. ИНН покупателя-юрлица или ИП
    social_certificate_payment VARCHAR(100),                   -- 84. Оплата социальным сертификатом
    dlv_prc NUMERIC(10, 4),                                    -- 85. Коэффициент доставки
    buyer_kpp VARCHAR(50),                                     -- 86. КПП покупателя-юрлица
    upd_ukd_number VARCHAR(100),                               -- 87. Номер УПД или УКД
    upd_ukd_date VARCHAR(50)                                   -- 88. Дата УПД или УКД
);

-- Индексы для быстрого поиска и фильтрации
CREATE INDEX idx_raw_fin_report_id ON staging.raw_financial_reports(report_id);
CREATE INDEX idx_raw_fin_report_type ON staging.raw_financial_reports(report_type);
CREATE INDEX idx_raw_fin_period ON staging.raw_financial_reports(date_from, date_to);
CREATE INDEX idx_raw_fin_nm_id ON staging.raw_financial_reports(nm_id);
CREATE INDEX idx_raw_fin_srid ON staging.raw_financial_reports(srid);