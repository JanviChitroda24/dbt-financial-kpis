-- Staging model: clean, typed, deduplicated stock prices
-- Source: raw_stock_prices from Project 01 Snowflake pipeline
-- Grain: one row per ticker per trading date

with source as (
    select * from {{ source('raw', 'raw_stock_prices') }}
),

-- Dedup: if the same ticker+date was loaded twice (e.g., re-upload),
-- keep the most recent load. This is the idempotency layer.
deduplicated as (
    select
        *,
        row_number() over (
            partition by ticker, date
            order by _loaded_at desc
        ) as _row_num
    from source
),

cleaned as (
    select
        -- Business columns
        date                as trading_date,
        ticker,
        round(open, 2)      as open_price,
        round(high, 2)      as high_price,
        round(low, 2)       as low_price,
        round(close, 2)     as close_price,
        volume,
        
        -- Derived: basic sanity flags
        case 
            when close <= 0 then true 
            else false 
        end as _is_invalid_price,
        
        case 
            when high < low then true 
            else false 
        end as _is_invalid_range,

        -- Audit trail (carried from raw)
        _loaded_at,
        _source_file,
        _batch_id
        
    from deduplicated
    where _row_num = 1  -- keep only the latest load per ticker+date
)

select * from cleaned
