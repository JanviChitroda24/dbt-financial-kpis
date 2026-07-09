-- Author: Janvi Chitroda | github.com/JanviChitroda24
{% snapshot snap_company_metadata %}

{{
    config(
        target_database='MARKET_DATA_DB',
        target_schema='SNAPSHOTS',
        unique_key='ticker',
        strategy='check',
        check_cols=['sector', 'industry', 'market_cap', 'company_name'],
        invalidate_hard_deletes=True
    )
}}

-- Track changes to company reference data
-- When sector, industry, market_cap, or company_name changes,
-- the old row gets an end date and a new row is inserted.
-- This is SCD-2: full history of every change, queryable at any point in time.

select
    ticker,
    company_name,
    sector,
    industry,
    market_cap,
    country,
    exchange,
    _loaded_at
from {{ source('raw', 'raw_company_metadata') }}

{% endsnapshot %}
