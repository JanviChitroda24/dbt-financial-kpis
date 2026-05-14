-- Staging model: company reference data
-- Source: raw_company_metadata
-- Grain: one row per ticker

with source as (
    select * from {{ source('raw', 'raw_company_metadata') }}
),

cleaned as (
    select
        ticker,
        company_name,
        sector,
        industry,
        market_cap,
        country,
        exchange,
        
        -- Derived: market cap tier for grouping
        case
            when market_cap >= 200000000000 then 'Mega Cap'
            when market_cap >= 10000000000  then 'Large Cap'
            when market_cap >= 2000000000   then 'Mid Cap'
            when market_cap >= 300000000    then 'Small Cap'
            else 'Micro Cap'
        end as market_cap_tier,
        
        _loaded_at,
        _source_file,
        _batch_id
        
    from source
)

select * from cleaned
