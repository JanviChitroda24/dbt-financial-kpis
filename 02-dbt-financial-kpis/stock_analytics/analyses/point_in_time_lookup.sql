-- ============================================================
-- Point-in-Time Lookup — SCD-2 Use Case
-- ============================================================
-- This is the key reason SCD-2 exists: reconstructing historical state.
-- "What was NVDA's sector classification on a specific date?"
-- Without SCD-2, you can only see today's value — history is lost.

-- Example: Was NVDA classified as 'Technology' or 'AI' on March 15, 2025?
SELECT 
    ticker,
    company_name,
    sector,
    dbt_valid_from,
    dbt_valid_to
FROM {{ ref('snap_company_metadata') }}
WHERE ticker = 'NVDA'
  AND dbt_valid_from <= '2025-03-15'
  AND (dbt_valid_to > '2025-03-15' OR dbt_valid_to IS NULL);


-- Generic point-in-time pattern (reusable for any date):
{% set as_of_date = "'2025-03-15'" %}

SELECT *
FROM {{ ref('snap_company_metadata') }}
WHERE dbt_valid_from <= {{ as_of_date }}::date
  AND (dbt_valid_to > {{ as_of_date }}::date OR dbt_valid_to IS NULL);


-- Full change history for a single ticker:
SELECT 
    ticker,
    sector,
    industry,
    market_cap,
    dbt_valid_from,
    dbt_valid_to,
    CASE WHEN dbt_valid_to IS NULL THEN 'CURRENT' ELSE 'HISTORICAL' END as record_status
FROM {{ ref('snap_company_metadata') }}
WHERE ticker = 'NVDA'
ORDER BY dbt_valid_from;
