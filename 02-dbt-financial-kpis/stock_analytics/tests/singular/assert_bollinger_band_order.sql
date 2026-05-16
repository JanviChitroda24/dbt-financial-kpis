-- Business rule: Bollinger upper >= mid >= lower (mathematical constraint)

select
    trading_date,
    ticker,
    bollinger_upper,
    bollinger_mid,
    bollinger_lower
from {{ ref('int_stock_metrics') }}
where bollinger_upper is not null
  and (bollinger_upper < bollinger_mid
       or bollinger_mid < bollinger_lower)
