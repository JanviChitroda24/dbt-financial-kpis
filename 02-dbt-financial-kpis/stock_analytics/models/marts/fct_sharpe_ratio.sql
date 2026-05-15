-- ============================================================================
-- Sharpe Ratio: risk-adjusted return metric
-- ============================================================================
-- PURPOSE:
--   The Sharpe Ratio answers: "For each unit of risk I took, how much return
--   did I get?" It's the gold standard metric for comparing investments
--   because raw returns alone are misleading:
--     - Stock A: +20% return, 40% volatility → risky bet that paid off
--     - Stock B: +15% return, 10% volatility → consistent winner
--     - Sharpe says Stock B is BETTER despite lower raw return
--
-- FORMULA:
--   Daily Sharpe = avg(daily return) / stddev(daily return)
--   Annualized Sharpe = Daily Sharpe × √252
--
-- WHY √252?
--   252 = approximate number of trading days per year.
--   Daily Sharpe is tiny (returns are small daily). Multiplying by √252
--   scales it to an annual figure that's comparable across the industry.
--   This is standard financial practice (see: CFA curriculum, Investopedia).
--
-- SIMPLIFICATION: We set the risk-free rate to 0.
--   The textbook formula is (return - risk_free_rate) / volatility.
--   In practice, for relative comparisons within the same time period,
--   the risk-free rate cancels out (same constant subtracted from all).
--   For absolute interpretation, note that real Sharpe would be ~0.1-0.2
--   lower with current Treasury rates.
--
-- GRAIN: one row per ticker per month
--   Monthly because daily Sharpe is too noisy, and annual is too coarse.
--   Monthly gives actionable granularity for portfolio rebalancing.
--
-- MATERIALIZATION: table
-- ============================================================================

-- CTE 1: Get daily returns with a month label for grouping.
-- Filter out NULLs (first trading day per ticker has no return).
with daily as (
    select
        ticker,
        trading_date,
        daily_return_pct,
        -- DATE_TRUNC groups all days in a month to the same value
        -- e.g., 2026-05-01, 2026-05-14, 2026-05-28 all → 2026-05-01
        date_trunc('month', trading_date) as month_start
    from {{ ref('fct_daily_stock_performance') }}
    where daily_return_pct is not null
),

-- CTE 2: Compute monthly statistics needed for Sharpe.
monthly_stats as (
    select
        ticker,
        month_start,
        count(*) as trading_days,
        round(avg(daily_return_pct), 6) as avg_daily_return,
        round(stddev(daily_return_pct), 6) as stddev_daily_return
    from daily
    group by ticker, month_start
    -- HAVING >= 15: require at least 15 trading days in the month.
    -- A full month has ~21 trading days. With < 15, the standard
    -- deviation is unreliable (small sample = noisy estimate).
    -- This filters out partial months (stock IPO'd mid-month,
    -- or current month isn't complete yet).
    having count(*) >= 15
),

-- CTE 3: Compute Sharpe ratio and assign human-readable rating.
final as (
    select
        ticker,
        month_start,
        trading_days,
        avg_daily_return,
        stddev_daily_return,

        -- Daily Sharpe: raw ratio before annualization.
        -- Guard: if stddev = 0, the stock didn't move at all that month
        -- (theoretically possible, practically rare). Division by zero → NULL.
        case
            when stddev_daily_return > 0
            then round(avg_daily_return / stddev_daily_return, 4)
            else null
        end as daily_sharpe,

        -- Annualized Sharpe: the industry-standard figure.
        -- √252 ≈ 15.87 — scales daily to yearly.
        case
            when stddev_daily_return > 0
            then round(
                (avg_daily_return / stddev_daily_return) * sqrt(252),
            4)
            else null
        end as annualized_sharpe,

        -- Rating: industry-standard interpretation brackets.
        -- These thresholds are widely cited (Investopedia, CFA materials):
        --   > 2.0 = Excellent (hedge fund territory)
        --   > 1.0 = Good (beating the market with reasonable risk)
        --   > 0.0 = Below Average (positive but not risk-efficient)
        --   < 0.0 = Negative (losing money — risk produced negative returns)
        case
            when (avg_daily_return / nullif(stddev_daily_return, 0)) * sqrt(252) > 2 then 'Excellent'
            when (avg_daily_return / nullif(stddev_daily_return, 0)) * sqrt(252) > 1 then 'Good'
            when (avg_daily_return / nullif(stddev_daily_return, 0)) * sqrt(252) > 0 then 'Below Average'
            else 'Negative'
        end as sharpe_rating

    from monthly_stats
)

select * from final
