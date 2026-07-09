-- Author: Janvi Chitroda | github.com/JanviChitroda24
-- ============================================================================
-- Dimension: company reference data with SCD-2 history
-- ============================================================================
-- PURPOSE:
--   Provide a single, query-ready company dimension that enriches every fact
--   table with company attributes (sector, industry, market cap tier).
--   Also surfaces SCD-2 metadata so analysts can see which companies have
--   had classification changes without querying the raw snapshot table.
--
-- WHY THIS IS A DIMENSION (not a fact):
--   Dimensions describe WHAT/WHO — static attributes that provide context.
--   Facts describe WHAT HAPPENED — measurable events over time.
--   Company metadata (name, sector, industry) describes the entity, not an event.
--
-- GRAIN: one row per ticker (current state only)
--   If you need historical state, query snap_company_metadata directly
--   with the point-in-time pattern (dbt_valid_from/dbt_valid_to).
--
-- MATERIALIZATION: table (configured in dbt_project.yml)
--   Unlike staging/intermediate (views), marts are tables because:
--   1. They're queried directly by BI tools — tables are faster
--   2. They represent the final contract — no compute on every query
--   3. Mart-level aggregations/joins are expensive to recompute on-the-fly
-- ============================================================================

-- CTE 1: Current company metadata from staging.
-- This gives us the LATEST state of each company — already cleaned,
-- with market_cap_tier derived, one row per ticker guaranteed.
with current_metadata as (
    select * from {{ ref('stg_company_metadata') }}
),

-- CTE 2: Aggregate snapshot history to get change counts per ticker.
-- We don't need the full SCD-2 history in this dimension — just a SUMMARY:
-- how many versions exist, when tracking started, when it last changed.
-- This lets analysts quickly filter to "companies that have changed" without
-- joining to the snapshot table themselves.
snapshot_history as (
    select
        ticker,
        count(*) as total_versions,
        min(dbt_valid_from) as first_tracked_at,
        max(dbt_updated_at) as last_updated_at
    from {{ ref('snap_company_metadata') }}
    group by ticker
)

select
    -- Core company attributes from staging
    m.ticker,
    m.company_name,
    m.sector,
    m.industry,
    m.market_cap,
    m.market_cap_tier,
    m.country,
    m.exchange,

    -- SCD-2 summary: how many times has this company's metadata changed?
    -- COALESCE to 1 because if a ticker exists in staging but not in the
    -- snapshot table (e.g., snapshot hasn't been run yet), it still has
    -- one "version" — the current one.
    coalesce(h.total_versions, 1) as metadata_versions,
    h.first_tracked_at,
    h.last_updated_at,

    -- Convenience boolean: quick filter for "show me companies that changed"
    -- Avoids analysts needing to write WHERE metadata_versions > 1
    case when coalesce(h.total_versions, 1) > 1 then true else false end as has_metadata_changes

from current_metadata m
-- LEFT JOIN because a company might exist in staging but not yet in
-- the snapshot table (if dbt snapshot hasn't been run). We don't want
-- to lose companies just because snapshot history is missing.
left join snapshot_history h on m.ticker = h.ticker
