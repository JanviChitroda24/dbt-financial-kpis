-- ============================================================================
-- Missing Trading Days — Data Completeness Check
-- ============================================================================
-- PURPOSE:
--   Identifies dates where a ticker SHOULD have trading data but doesn't.
--   Uses the generate_date_spine macro to create a
--   continuous calendar, cross-joins with all tickers to get "expected"
--   rows, then finds gaps by left-joining against actual data.
--
-- WHY THIS MATTERS:
--   Missing data is invisible — your moving averages, RSI, and Bollinger
--   Bands silently compute over fewer rows than expected. A "30-day MA"
--   computed over 25 actual days gives a different result than over 30.
--   This model makes the gaps visible and classifiable.
--
-- WEEKENDS:
--   Excluded via DAYOFWEEK filter. Snowflake's DAYOFWEEK: 0=Sun, 6=Sat.
--   Only Mon-Fri are considered "expected" trading days.
--
-- GRAIN: one row per ticker per missing date
-- MATERIALIZATION: view (inherits from intermediate layer config)
-- ============================================================================

with date_spine as (
    select
        dateadd(day, seq4(), (select min(trading_date) from {{ ref('stg_stock_prices') }})::date) as calendar_date
    from table(generator(rowcount => 3650))
    where calendar_date <= (select max(trading_date) from {{ ref('stg_stock_prices') }})::date
),

-- Only weekdays (Mon-Fri)
weekdays as (
    select calendar_date
    from date_spine
    where dayofweek(calendar_date) NOT IN (0, 6)  -- 0=Sun, 6=Sat in Snowflake
),

-- All tickers
tickers as (
    select distinct ticker
    from {{ ref('stg_stock_prices') }}
),

-- Cross join: every ticker × every weekday = expected rows
expected as (
    select
        t.ticker,
        w.calendar_date as expected_date
    from tickers t
    cross join weekdays w
),

-- Actual trading data
actual as (
    select distinct
        ticker,
        trading_date
    from {{ ref('stg_stock_prices') }}
),

-- Find the gaps
missing as (
    select
        e.ticker,
        e.expected_date as missing_date,
        dayname(e.expected_date) as day_of_week,

        case
            when e.expected_date IN (
                -- Known US market holidays (approximate)
                '2024-01-01', '2024-01-15', '2024-02-19', '2024-03-29',
                '2024-05-27', '2024-06-19', '2024-07-04', '2024-09-02',
                '2024-11-28', '2024-12-25',
                '2025-01-01', '2025-01-20', '2025-02-17', '2025-04-18',
                '2025-05-26', '2025-06-19', '2025-07-04', '2025-09-01',
                '2025-11-27', '2025-12-25',
                '2026-01-01', '2026-01-19', '2026-02-16', '2026-04-03',
                '2026-05-25', '2026-06-19', '2026-07-03', '2026-09-07',
                '2026-11-26', '2026-12-25'
            ) then 'Market Holiday'
            else 'Unexpected Gap'
        end as gap_reason

    from expected e
    left join actual a
        on e.ticker = a.ticker
        and e.expected_date = a.trading_date
    where a.trading_date is null
)

select * from missing
