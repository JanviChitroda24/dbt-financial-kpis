-- Business rule: high price must always be >= low price
-- Violation indicates corrupt source data

select
    trading_date,
    ticker,
    high_price,
    low_price
from {{ ref('stg_stock_prices') }}
where high_price < low_price
