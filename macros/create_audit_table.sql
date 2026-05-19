{% macro create_audit_table() %}
    {% set sql %}
        CREATE SCHEMA IF NOT EXISTS MARKET_DATA_DB.AUDIT;
        
        CREATE TABLE IF NOT EXISTS MARKET_DATA_DB.AUDIT.DBT_RUN_LOG (
            model_name VARCHAR,
            row_count NUMBER,
            run_started_at TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP(),
            run_status VARCHAR DEFAULT 'SUCCESS'
        );
    {% endset %}
    
    {% do run_query(sql) %}
    {{ log("Audit table MARKET_DATA_DB.AUDIT.DBT_RUN_LOG created or already exists.", info=True) }}
{% endmacro %}
