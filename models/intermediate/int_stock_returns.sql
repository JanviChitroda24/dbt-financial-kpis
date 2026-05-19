-- ============================================================================
-- Intermediate: daily returns and gain/loss split
-- ============================================================================
-- PURPOSE:
--   Compute the building blocks that RSI and other momentum indicators need.
--   This model exists because Snowflake (and most SQL engines) cannot nest
--   window functions — you can't put LAG() inside AVG() OVER() in the same
--   SELECT. So we split the work:
--     Step 1 (THIS model): LAG to get previous close → compute daily change
--     Step 2 (int_stock_metrics): AVG of gains/losses → compute RSI
--
-- GRAIN: one row per ticker per trading date
-- SOURCE: stg_stock_prices (via ref — not source, because we want the
--         deduplicated, cleaned version from staging)
-- MATERIALIZATION: view (configured in dbt_project.yml)
--   Views are ideal here because this is a pure derivation layer with no
--   aggregation — Snowflake computes it on-the-fly when downstream models
--   query it, always reflecting the latest staging data.
-- ============================================================================

-- CTE 1: Pull only valid prices from staging.
-- We filter out flagged rows HERE (not in staging) because staging's job is
-- to FLAG, not FILTER. The intermediate layer makes the business decision:
-- "we don't want invalid prices in our metrics."
with prices as (
    select * from {{ ref('stg_stock_prices') }}
    where _is_invalid_price = false
      and _is_invalid_range = false
),

-- CTE 2: Compute daily returns using LAG window function.
-- LAG(close_price) OVER (PARTITION BY ticker ORDER BY trading_date)
-- gives us yesterday's close for the same ticker, which is the foundation
-- for every return-based metric downstream.
with_returns as (
    select
        trading_date,
        ticker,
        open_price,
        high_price,
        low_price,
        close_price,
        volume,

        -- Previous day's close (per ticker). NULL on the first trading day
        -- because there IS no previous day — and that's honest.
        lag(close_price) over (
            partition by ticker order by trading_date
        ) as prev_close,

        -- Daily return as a percentage: ((today - yesterday) / yesterday) * 100
        -- NULLIF guards against division-by-zero if prev_close is 0 (unlikely
        -- for real stocks, but defensive coding matters in pipelines).
        -- Rounded to 4 decimals: enough precision for volatility calculations
        -- without storing floating-point noise.
        round(
            (close_price - lag(close_price) over (partition by ticker order by trading_date))
            / nullif(lag(close_price) over (partition by ticker order by trading_date), 0) * 100,
        4) as daily_return_pct,

        -- Raw price change in dollars (not percentage).
        -- Used for gain/loss split below — RSI works on absolute changes,
        -- not percentage returns.
        close_price - lag(close_price) over (
            partition by ticker order by trading_date
        ) as price_change,

        -- Intraday range as percentage of close: ((high - low) / close) * 100
        -- Measures how much the price swung WITHIN the day.
        -- Useful for volatility analysis and identifying high-activity days.
        round((high_price - low_price) / nullif(close_price, 0) * 100, 4) as daily_range_pct,

        _loaded_at

    from prices
),

-- CTE 3: Split price_change into gain and loss columns.
-- RSI formula needs average gains and average losses SEPARATELY.
-- By splitting here, int_stock_metrics can simply do AVG(gain) and AVG(loss)
-- without any CASE logic — clean separation of concerns.
with_gains_losses as (
    select
        *,
        -- Gain: positive price changes only (0 when price dropped)
        case when price_change > 0 then price_change else 0 end as gain,
        -- Loss: absolute value of negative changes (0 when price rose)
        -- ABS() so that losses are always positive numbers — makes the
        -- RSI ratio (gain/loss) work correctly.
        case when price_change < 0 then abs(price_change) else 0 end as loss
    from with_returns
)

select * from with_gains_losses
