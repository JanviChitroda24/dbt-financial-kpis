-- Business rule: daily return should not exceed ±50%
-- A >50% daily move is almost certainly a data quality issue
-- (even extreme events like circuit breakers cap at ~20%)

select
    trading_date,
    ticker,
    daily_return_pct
from {{ ref('int_stock_returns') }}
where abs(daily_return_pct) > 50
  and daily_return_pct is not null
