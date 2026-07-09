-- Author: Janvi Chitroda | github.com/JanviChitroda24
-- ============================================================================
-- Intermediate: rolling financial metrics computed via macros
-- ============================================================================
-- PURPOSE:
--   Build on int_stock_returns to add the technical indicators that analysts
--   and portfolio dashboards actually consume:
--     - Moving Averages (7/30/200-day) — trend identification
--     - Volatility (30-day std dev of returns) — risk measurement
--     - RSI (14-day) — momentum / overbought-oversold signal
--     - Bollinger Bands (20-day) — price envelope for mean-reversion
--     - Volume Ratio (30-day) — unusual trading activity detection
--
-- WHY A SEPARATE MODEL FROM int_stock_returns?
--   1. Snowflake can't nest window functions. int_stock_returns computes
--      gain/loss via LAG; this model computes AVG(gain) via a rolling window.
--      Two separate SELECTs = no nesting.
--   2. Single responsibility: int_stock_returns = "what happened today"
--      int_stock_metrics = "what does the trend look like"
--
-- GRAIN: one row per ticker per trading date (inherited from int_stock_returns)
-- MATERIALIZATION: view (no aggregation, pure derivation)
-- ============================================================================

with base as (
    select * from {{ ref('int_stock_returns') }}
),

-- CTE 1: Add moving averages, volatility, volume ratio, and RSI components.
-- Moving averages use the calculate_moving_average macro, which:
--   - Returns NULL when fewer than window_size rows exist (no partial averages)
--   - Uses ROWS BETWEEN (counts trading days, not calendar days)
--   - Rounds to 4 decimal places
with_moving_averages as (
    select
        *,

        -- ----------------------------------------------------------------
        -- MOVING AVERAGES: Simple Moving Average (SMA) at 3 time horizons.
        -- Short-term MA crossing above long-term MA = bullish signal
        -- ("golden cross"); below = bearish ("death cross").
        -- ----------------------------------------------------------------

        -- 7-day MA: captures the weekly trend. Most responsive to price
        -- changes. NULL for the first 6 rows per ticker.
        {{ calculate_moving_average('close_price', 7, 'ticker', 'trading_date') }} as ma_7d,

        -- 30-day MA: roughly one trading month. Smooths out daily noise.
        -- NULL for the first 29 rows per ticker.
        {{ calculate_moving_average('close_price', 30, 'ticker', 'trading_date') }} as ma_30d,

        -- 200-day MA: the institutional benchmark. Price above 200-day MA
        -- is broadly considered "bullish"; below is "bearish".
        -- NULL for the first 199 rows per ticker (~10 months of data).
        {{ calculate_moving_average('close_price', 200, 'ticker', 'trading_date') }} as ma_200d,

        -- ----------------------------------------------------------------
        -- VOLATILITY: 30-day rolling standard deviation of daily returns.
        -- Uses calculate_rolling_stddev macro with same NULL-safe guard.
        -- Applied to daily_return_pct (not raw price) so stocks at different
        -- price levels are comparable. High = risky, Low = stable.
        -- ----------------------------------------------------------------
        {{ calculate_rolling_stddev('daily_return_pct', 30, 'ticker', 'trading_date') }} as volatility_30d,

        -- ----------------------------------------------------------------
        -- VOLUME RATIO: today's volume / 30-day average volume.
        -- > 2.0 = unusual activity (earnings, news, institutional moves)
        -- < 0.5 = low interest / holiday period
        -- Unlike MAs and volatility, this uses inline SQL (not a macro)
        -- because it's a one-off ratio, not a reusable pattern.
        -- ----------------------------------------------------------------
        round(volume / nullif(
            avg(volume) over (
                partition by ticker
                order by trading_date
                rows between 29 preceding and current row
            ), 0
        ), 2) as volume_ratio_30d,

        -- ----------------------------------------------------------------
        -- RSI COMPONENTS: average gain and average loss over 14 days.
        -- These are the inputs to the RSI formula computed in the next CTE.
        -- We compute them here (not in the same SELECT as RSI) because
        -- you can't reference a column alias in the same SELECT where
        -- it's defined — SQL evaluates all columns in a SELECT simultaneously.
        -- ----------------------------------------------------------------
        avg(gain) over (
            partition by ticker
            order by trading_date
            rows between 13 preceding and current row
        ) as avg_gain_14d,

        avg(loss) over (
            partition by ticker
            order by trading_date
            rows between 13 preceding and current row
        ) as avg_loss_14d

    from base
),

-- CTE 2: Compute RSI from avg_gain/avg_loss and add Bollinger Bands.
-- These depend on columns created in with_moving_averages, so they MUST
-- be in a separate CTE (SQL doesn't allow referencing aliases from the
-- same SELECT level).
with_rsi_and_bollinger as (
    select
        *,

        -- ----------------------------------------------------------------
        -- RSI (Relative Strength Index): momentum oscillator (0-100).
        --   > 70 = overbought (stock may be overvalued → potential sell)
        --   < 30 = oversold (stock may be undervalued → potential buy)
        --   ≈ 50 = neutral momentum
        --
        -- Formula: RSI = 100 - (100 / (1 + RS))
        --   where RS = avg_gain / avg_loss
        --
        -- Edge cases handled:
        --   - avg_loss = 0 and avg_gain > 0: 14 straight days of gains
        --     → RS is infinite → RSI = 100 (maximum bullish)
        --   - Both NULL (insufficient data): return NULL (honest)
        -- ----------------------------------------------------------------
        case
            when avg_gain_14d is not null and avg_loss_14d is not null and avg_loss_14d > 0
            then round(100 - (100 / (1 + (avg_gain_14d / avg_loss_14d))), 2)
            when avg_loss_14d = 0 and avg_gain_14d > 0
            then 100
            else null
        end as rsi_14d,

        -- ----------------------------------------------------------------
        -- BOLLINGER BANDS: price envelope based on statistical deviation.
        -- Created by John Bollinger — the most widely used volatility band.
        --
        --   Middle band = 20-day SMA (the "center line")
        --   Upper band  = Middle + 2 × 20-day std dev
        --   Lower band  = Middle - 2 × 20-day std dev
        --
        -- Interpretation:
        --   Price near upper band → stock is "expensive" relative to recent history
        --   Price near lower band → stock is "cheap" relative to recent history
        --   Bands widening → volatility increasing
        --   Bands narrowing → "squeeze" → big move coming
        --
        -- Why 20 days and 2 std devs?
        --   Bollinger's original parameters. 20 trading days ≈ 1 calendar
        --   month. 2 std devs captures ~95% of price action under normal
        --   distribution assumptions.
        -- ----------------------------------------------------------------
        {{ calculate_moving_average('close_price', 20, 'ticker', 'trading_date') }} as bollinger_mid,

        {{ calculate_moving_average('close_price', 20, 'ticker', 'trading_date') }}
            + 2 * {{ calculate_rolling_stddev('close_price', 20, 'ticker', 'trading_date') }}
            as bollinger_upper,

        {{ calculate_moving_average('close_price', 20, 'ticker', 'trading_date') }}
            - 2 * {{ calculate_rolling_stddev('close_price', 20, 'ticker', 'trading_date') }}
            as bollinger_lower

    from with_moving_averages
)

select * from with_rsi_and_bollinger
