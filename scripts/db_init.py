import os
import psycopg2
from dotenv import load_dotenv

# Корректно находим .env в папке scripts/
BASE_DIR = os.path.dirname(os.path.dirname(__file__))
load_dotenv(dotenv_path=os.path.join(BASE_DIR, 'scripts', '.env'))

def init_db():
    dbname = "wb_analytics"
    user = os.getenv("DB_USER")
    password = os.getenv("DB_PASSWORD")
    host = os.getenv("DB_HOST", "localhost")
    port = os.getenv("DB_PORT", "5432")
    
    sql_files = [
        '04_create_staging_products.sql',
        '06_create_staging_raw_financial_reports.sql',
        '07_create_staging_cost_prices.sql',
        '08_create_raw_content_cards.sql',
        '09_create_raw_feedbacks.sql',
        '10_create_raw_questions.sql',
        '11_create_raw_sales_funnel_products.sql',
        '12_create_raw_sales_funnel_products_history.sql',
        '13_create_raw_advert_promotion_count.sql',
        '14_create_raw_advert_v3_adverts.sql',
        '15_create_raw_advert_v4_fullstats.sql',
        '16_create_raw_advert_v0_positions.sql',
    ]
    core_sql_files = [
        '00_init_core_schema.sql',
        '01_dim_products.sql',
        '02_dim_cost_prices.sql',
        '03_fct_orders.sql',
        '04_fct_sales.sql',
        '05_fct_stocks.sql',
        '06_fct_financial_reports.sql',
        '07_dim_content_cards.sql',
        '08_fct_feedbacks.sql',
        '09_fct_questions.sql',
    ]
    mart_sql_files = [
        '00_init_mart_schema.sql',
        '01_unit_economics_sku.sql',
        '02_sales_dynamics_daily.sql',
        '03_stocks_and_turnover.sql',
        '04_pnl_summary.sql',
        '05_content_and_feedback_analysis.sql',
        '06_fct_sales_pnl_daily_sku.sql',
        '07_dim_sku.sql',
        '08_dim_geography.sql',
        '09_dim_date.sql',
        '10_dim_times.sql',
        '11_fct_orders.sql',
        '12_dim_content_seo.sql',
    ]

    try:
        conn = psycopg2.connect(
            dbname=dbname, user=user, password=password, host=host, port=port
        )
        cursor = conn.cursor()
        
        print("Подключение к PostgreSQL успешно. Создаем схему staging...")
        cursor.execute("CREATE SCHEMA IF NOT EXISTS staging;")
        cursor.execute("CREATE SCHEMA IF NOT EXISTS core;")

        for sql_file in sql_files:
            sql_file_path = os.path.join(BASE_DIR, 'sql', 'staging', sql_file)
            if not os.path.exists(sql_file_path):
                print(f"Ошибка: SQL-файл не найден по пути {sql_file_path}")
                return

            with open(sql_file_path, 'r', encoding='utf-8') as f:
                sql_script = f.read()

            cursor.execute(sql_script)
            print(f"SQL-скрипт {sql_file} успешно инициализирован.")

        for sql_file in core_sql_files:
            sql_file_path = os.path.join(BASE_DIR, 'sql', 'core', sql_file)
            if not os.path.exists(sql_file_path):
                print(f"Ошибка: SQL-файл не найден по пути {sql_file_path}")
                return

            with open(sql_file_path, 'r', encoding='utf-8') as f:
                sql_script = f.read()

            cursor.execute(sql_script)
            print(f"SQL-скрипт core/{sql_file} успешно инициализирован.")

        cursor.execute("CREATE SCHEMA IF NOT EXISTS mart;")

        for sql_file in mart_sql_files:
            sql_file_path = os.path.join(BASE_DIR, 'sql', 'mart', sql_file)
            if not os.path.exists(sql_file_path):
                print(f"Ошибка: SQL-файл не найден по пути {sql_file_path}")
                return

            with open(sql_file_path, 'r', encoding='utf-8') as f:
                sql_script = f.read()

            cursor.execute(sql_script)
            print(f"SQL-скрипт mart/{sql_file} успешно инициализирован.")

        conn.commit()
        
    except Exception as e:
        print(f"Критическая ошибка при инициализации базы данных: {e}")
        if 'conn' in locals():
            conn.rollback()
    finally:
        if 'cursor' in locals():
            cursor.close()
        if 'conn' in locals():
            conn.close()

if __name__ == "__main__":
    init_db()
