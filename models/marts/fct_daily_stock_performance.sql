-- Author: Janvi Chitroda | github.com/JanviChitroda24
-- ============================================================================
-- Fact table: daily stock performance with all financial KPIs
-- ============================================================================
-- PURPOSE:
--   The PRIMARY analytics table — this is what a BI tool, analyst, or
--   dashboard queries. It combines:
--     - Price data (OHLCV) from staging
--     - Technical indicators from intermediate (MAs, RSI, Bollinger)
--     - Company attributes from dim_company (sector, industry, tier)
--     - Derived trading SIGNALS (human-readable labels from raw numbers)
--
--   This model is the "star schema center" — fact table surrounded by
--   dimensions. In our project, the main join is fact ← dim_company.
--
-- WHY SIGNALS LIVE HERE (not in intermediate):
--   Intermediate computes raw NUMBERS (RSI = 72.5, MA_7d = 145.30).
--   Marts add BUSINESS INTERPRETATION ("Overbought", "Bullish").
--   This separation means if the business redefines "overbought" from
--   RSI > 70 to RSI > 75, you change ONE model (this one), not the
--   underlying metric calculations.
--
-- INCREMENTAL: only processes new trading dates since last run
--   On first run (or --full-refresh): builds the entire table
--   On subsequent runs: merges only new ticker+date combinations
--   Production impact: ~25 rows/day instead of ~39,772 = 99.9% reduction
--
-- GRAIN: one row per ticker per trading date
-- MATERIALIZATION: incremental (merge strategy on ticker + trading_date)
-- ============================================================================

{{
    config(
        materialized='incremental',
        unique_key=['ticker', 'trading_date'],
        incremental_strategy='merge',
        on_schema_change='append_new_columns'
    )
}}

with metrics as (
    select * from {{ ref('int_stock_metrics') }}
    
    {% if is_incremental() %}
        -- Only process rows newer than the latest date already in this table
        where trading_date > (select max(trading_date) from {{ this }})
    {% endif %}
),

company as (
    select * from {{ ref('dim_company') }}
),

final as (
    select
        -- =============================================================
        -- KEYS: trading_date + ticker form the composite primary key
        -- =============================================================
        m.trading_date,
        m.ticker,

        -- =============================================================
        -- DENORMALIZED DIMENSION ATTRIBUTES
        -- Pulled from dim_company via JOIN so analysts don't need to
        -- write their own JOIN every time they query this table.
        -- This is standard star schema design: "wide fact table."
        -- =============================================================
        c.company_name,
        c.sector,
        c.industry,
        c.market_cap_tier,

        -- =============================================================
        -- RAW PRICE DATA (OHLCV)
        -- Carried through from staging → intermediate → here unchanged.
        -- These are the foundational numbers everything else derives from.
        -- =============================================================
        m.open_price,
        m.high_price,
        m.low_price,
        m.close_price,
        m.volume,

        -- =============================================================
        -- DAILY METRICS (from int_stock_returns)
        -- =============================================================
        m.daily_return_pct,
        m.daily_range_pct,

        -- =============================================================
        -- TREND INDICATORS (from int_stock_metrics via macros)
        -- =============================================================
        m.ma_7d,
        m.ma_30d,
        m.ma_200d,

        -- =============================================================
        -- RISK INDICATORS (from int_stock_metrics)
        -- =============================================================
        m.volatility_30d,
        m.volume_ratio_30d,

        -- =============================================================
        -- MOMENTUM INDICATORS (from int_stock_metrics)
        -- =============================================================
        m.rsi_14d,

        -- =============================================================
        -- BOLLINGER BANDS (from int_stock_metrics)
        -- =============================================================
        m.bollinger_upper,
        m.bollinger_mid,
        m.bollinger_lower,

        -- =============================================================
        -- DERIVED SIGNAL: Bollinger %B
        -- Normalizes the current price's position within the bands to
        -- a 0-1 scale (can exceed 0 or 1 when price breaks out).
        --   0 = at lower band, 1 = at upper band
        --   > 1 = above upper band (strong uptrend or overextended)
        --   < 0 = below lower band (strong downtrend or oversold)
        -- Why compute here and not in intermediate? Because %B is a
        -- BUSINESS INTERPRETATION of the raw bands, not a raw metric.
        -- =============================================================
        case
            when m.bollinger_upper is not null and m.bollinger_lower is not null
            then round(
                (m.close_price - m.bollinger_lower)
                / nullif(m.bollinger_upper - m.bollinger_lower, 0),
            4)
            else null
        end as bollinger_pct_b,

        -- =============================================================
        -- DERIVED SIGNAL: RSI interpretation
        -- Converts the raw RSI number (0-100) into a human-readable
        -- trading signal. These thresholds (70/30) are the standard
        -- Wilder values used by Bloomberg, TradingView, etc.
        -- =============================================================
        case
            when m.rsi_14d > 70 then 'Overbought'
            when m.rsi_14d < 30 then 'Oversold'
            when m.rsi_14d is not null then 'Neutral'
            else null
        end as rsi_signal,

        -- =============================================================
        -- DERIVED SIGNAL: Short-term trend (7d vs 30d MA crossover)
        -- "Golden cross" (7d crosses above 30d) = Bullish
        -- "Death cross" (7d crosses below 30d) = Bearish
        -- NULL when 30d MA isn't available yet (insufficient history)
        -- =============================================================
        case
            when m.ma_7d > m.ma_30d and m.ma_30d is not null then 'Bullish'
            when m.ma_7d < m.ma_30d and m.ma_30d is not null then 'Bearish'
            else null
        end as trend_signal_short,

        -- =============================================================
        -- DERIVED SIGNAL: Long-term trend (price vs 200d MA)
        -- The 200-day MA is the institutional benchmark.
        -- Price above = broad uptrend; below = broad downtrend.
        -- =============================================================
        case
            when m.close_price > m.ma_200d and m.ma_200d is not null then 'Above 200d MA'
            when m.close_price < m.ma_200d and m.ma_200d is not null then 'Below 200d MA'
            else null
        end as trend_signal_long

    from metrics m
    -- LEFT JOIN: keep all price rows even if company metadata is missing.
    -- An unmatched ticker gets NULLs for sector/industry/tier — but we
    -- don't lose price data. In practice, all 25 tickers have metadata,
    -- but LEFT JOIN is defensive coding against future additions.
    left join company c on m.ticker = c.ticker
)

select * from final
