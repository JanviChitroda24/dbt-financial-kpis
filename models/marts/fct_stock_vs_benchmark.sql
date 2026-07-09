-- Author: Janvi Chitroda | github.com/JanviChitroda24
-- ============================================================================
-- Fact table: stock performance vs sector benchmark
-- ============================================================================
-- PURPOSE:
--   Calculates "alpha" — how much each stock outperformed or underperformed
--   its sector's benchmark ETF on a monthly basis. This is the metric
--   portfolio managers use to evaluate whether a stock pick added value
--   beyond just riding the sector trend.
--
--   Example: NVDA returned 8% in January while XLK (Tech ETF) returned 3%.
--   Alpha = +5% — NVDA outperformed its benchmark.
--
-- SOURCE DATA:
--   Stock returns come from fct_daily_stock_performance (our pipeline).
--   Benchmark returns come from sector_benchmarks seed (static reference).
--
-- GRAIN: one row per ticker per month
-- MATERIALIZATION: table (default from dbt_project.yml marts config)
-- ============================================================================

with monthly_stock as (
    select
        ticker,
        sector,
        date_trunc('month', trading_date) as month_start,
        count(*) as trading_days,
        round(avg(daily_return_pct), 6) as avg_daily_return,
        round(sum(daily_return_pct), 4) as cumulative_monthly_return
    from {{ ref('fct_daily_stock_performance') }}
    where daily_return_pct is not null
    group by ticker, sector, date_trunc('month', trading_date)
    having count(*) >= 15
),

benchmarks as (
    select * from {{ ref('sector_benchmarks') }}
),

with_benchmark as (
    select
        s.ticker,
        s.sector,
        s.month_start,
        s.trading_days,
        s.avg_daily_return,
        s.cumulative_monthly_return,

        b.benchmark_etf,
        b.daily_benchmark_return,

        -- Monthly benchmark return (daily × trading days)
        round(b.daily_benchmark_return * s.trading_days, 4) as benchmark_monthly_return,

        -- Alpha = stock return - benchmark return
        round(
            s.cumulative_monthly_return - (b.daily_benchmark_return * s.trading_days),
        4) as monthly_alpha,

        -- Relative performance ratio
        case
            when b.daily_benchmark_return * s.trading_days != 0
            then round(
                s.cumulative_monthly_return / (b.daily_benchmark_return * s.trading_days),
            4)
            else null
        end as relative_performance,

        -- Signal
        case
            when s.cumulative_monthly_return > (b.daily_benchmark_return * s.trading_days) then 'Outperforming'
            when s.cumulative_monthly_return < (b.daily_benchmark_return * s.trading_days) then 'Underperforming'
            else 'In Line'
        end as alpha_signal

    from monthly_stock s
    left join benchmarks b on s.sector = b.sector
)

select * from with_benchmark
