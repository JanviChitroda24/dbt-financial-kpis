-- ============================================================================
-- Fact table: sector-level daily performance aggregates
-- ============================================================================
-- PURPOSE:
--   Enables cross-sector comparison — "Which sector performed best today?"
--   "Is Technology more volatile than Healthcare?" "Are most Energy stocks
--   overbought right now?"
--
--   This aggregates from the ticker-level fact table up to the sector level,
--   producing one summary row per sector per day.
--
-- WHY A SEPARATE MODEL (not a BI-layer aggregation)?
--   1. Pre-computing sector aggregates avoids BI tools recalculating on
--      every dashboard refresh (expensive with 25 tickers × 1500+ days)
--   2. Standardizes the definition of "sector return" — everyone uses
--      the same avg/median/dispersion, not their own ad-hoc formulas
--   3. Enables sector-vs-sector time series without complex BI SQL
--
-- GRAIN CHANGE: this model CHANGES the grain from ticker-level to
-- sector-level. This is a key distinction — intermediate models preserve
-- grain, marts can change it based on the analytical question.
--
-- GRAIN: one row per sector per trading date
-- MATERIALIZATION: table
-- ============================================================================

-- CTE 1: Pull from the main fact table, filtering out rows without returns.
-- The first trading day per ticker has NULL daily_return_pct (no prior close).
-- Including those would skew sector averages downward (NULL → 0 in avg).
with daily_performance as (
    select * from {{ ref('fct_daily_stock_performance') }}
    where daily_return_pct is not null
),

-- CTE 2: Aggregate everything to the sector + date level.
sector_daily as (
    select
        trading_date,
        sector,

        -- How many unique stocks contributed to this sector's numbers today.
        -- Important context: a "sector average" from 1 stock vs 8 stocks
        -- has very different reliability.
        count(distinct ticker) as stock_count,

        -- AVERAGE return: the typical stock in this sector today.
        -- Mean is sensitive to outliers — one stock with +20% pulls the
        -- whole sector average up even if others were flat.
        round(avg(daily_return_pct), 4) as avg_sector_return_pct,

        -- MEDIAN return: the "middle" stock's performance.
        -- More robust than average — not skewed by outliers.
        -- If avg >> median, one stock is dominating the sector.
        round(median(daily_return_pct), 4) as median_sector_return_pct,

        -- Range: best and worst individual stock performance in the sector.
        -- Useful for identifying if sector movement was broad or driven by
        -- a single name (max much higher than avg = single-stock effect).
        max(daily_return_pct) as max_return_pct,
        min(daily_return_pct) as min_return_pct,

        -- DISPERSION: std dev of returns across stocks within the sector.
        -- High dispersion = stocks moving independently (stock-specific news)
        -- Low dispersion = stocks moving together (macro/sector-wide event)
        round(stddev(daily_return_pct), 4) as sector_dispersion,

        -- Average RSI across the sector — is the whole sector overbought?
        round(avg(rsi_14d), 2) as avg_sector_rsi,

        -- Total volume across all stocks in the sector — sector-level
        -- activity indicator. Spikes signal institutional rotation.
        sum(volume) as total_sector_volume,

        -- Signal counts: how many stocks in this sector show each signal?
        -- These power dashboard widgets like "5 of 8 Tech stocks are overbought."
        -- COUNT_IF is a Snowflake shorthand for SUM(CASE WHEN ... THEN 1 ELSE 0 END).
        count_if(rsi_signal = 'Overbought') as overbought_count,
        count_if(rsi_signal = 'Oversold') as oversold_count,
        count_if(trend_signal_short = 'Bullish') as bullish_count,
        count_if(trend_signal_short = 'Bearish') as bearish_count

    from daily_performance
    group by trading_date, sector
)

-- Final SELECT: add sector-level momentum interpretation.
-- This is a majority-vote signal: if more stocks are bullish than bearish,
-- the sector overall is bullish. Simple but effective for dashboards.
select
    *,

    case
        when bullish_count > bearish_count then 'Sector Bullish'
        when bearish_count > bullish_count then 'Sector Bearish'
        else 'Mixed'
    end as sector_momentum

from sector_daily
