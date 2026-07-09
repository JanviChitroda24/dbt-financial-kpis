-- Author: Janvi Chitroda | github.com/JanviChitroda24
-- Golden Cross / Death Cross detection
-- Golden Cross: 30-day MA crosses ABOVE 200-day MA (bullish signal)
-- Death Cross: 30-day MA crosses BELOW 200-day MA (bearish signal)
-- These are the most widely followed technical trading signals
-- Grain: one row per ticker per crossover event

with daily as (
    select
        trading_date,
        ticker,
        close_price,
        ma_30d,
        ma_200d,

        -- Current position: is 30d MA above or below 200d MA?
        case
            when ma_30d > ma_200d then 'ABOVE'
            when ma_30d < ma_200d then 'BELOW'
            else 'EQUAL'
        end as ma_position,

        -- Previous day's position (used to detect the crossover moment)
        lag(
            case
                when ma_30d > ma_200d then 'ABOVE'
                when ma_30d < ma_200d then 'BELOW'
                else 'EQUAL'
            end
        ) over (partition by ticker order by trading_date) as prev_ma_position

    from {{ ref('fct_daily_stock_performance') }}
    where ma_30d is not null
      and ma_200d is not null
),

crossovers as (
    select
        trading_date as signal_date,
        ticker,
        close_price,
        ma_30d,
        ma_200d,

        case
            when ma_position = 'ABOVE' and prev_ma_position = 'BELOW' then 'Golden Cross'
            when ma_position = 'BELOW' and prev_ma_position = 'ABOVE' then 'Death Cross'
        end as signal_type,

        case
            when ma_position = 'ABOVE' and prev_ma_position = 'BELOW' then 'Bullish — 30d MA crossed above 200d MA'
            when ma_position = 'BELOW' and prev_ma_position = 'ABOVE' then 'Bearish — 30d MA crossed below 200d MA'
        end as signal_description,

        -- How far apart are the MAs at crossover? (momentum strength indicator)
        round(abs(ma_30d - ma_200d), 2) as ma_spread,
        round(abs(ma_30d - ma_200d) / nullif(ma_200d, 0) * 100, 4) as ma_spread_pct

    from daily
    where (ma_position = 'ABOVE' and prev_ma_position = 'BELOW')
       or (ma_position = 'BELOW' and prev_ma_position = 'ABOVE')
)

select * from crossovers
order by signal_date desc, ticker
