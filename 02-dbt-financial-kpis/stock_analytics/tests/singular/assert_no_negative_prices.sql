-- Business rule: stock prices should never be negative
-- This test returns rows that violate the rule (test passes if 0 rows)

select
    trading_date,
    ticker,
    close_price,
    open_price,
    high_price,
    low_price
from {{ ref('stg_stock_prices') }}
where close_price < 0
   or open_price < 0
   or high_price < 0
   or low_price < 0
