{#
  Override dbt's default schema naming.
  
  Default behavior: dbt creates schemas like DBT_STOCK_ANALYTICS_staging
  Custom behavior: uses just the custom_schema_name if provided (e.g., "STAGING")
  
  This produces cleaner schema names:
    - STAGING instead of DBT_STOCK_ANALYTICS_staging
    - INTERMEDIATE instead of DBT_STOCK_ANALYTICS_intermediate  
    - MARTS instead of DBT_STOCK_ANALYTICS_marts
  
  If no custom schema is specified, falls back to the default target schema.
#}

{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- set default_schema = target.schema -%}
    {%- if custom_schema_name is none -%}
        {{ default_schema }}
    {%- else -%}
        {{ custom_schema_name | trim }}
    {%- endif -%}
{%- endmacro %}
