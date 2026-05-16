-- Business rule: trading volume should be positive on any trading day

select
    trading_date,
    ticker,
    volume
from {{ ref('stg_stock_prices') }}
where volume <= 0
  or volume is null
