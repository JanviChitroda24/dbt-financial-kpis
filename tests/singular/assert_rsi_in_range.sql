-- Business rule: RSI must be between 0 and 100 (mathematical constraint)

select
    trading_date,
    ticker,
    rsi_14d
from {{ ref('int_stock_metrics') }}
where rsi_14d is not null
  and (rsi_14d < 0 or rsi_14d > 100)
