-- Author: Janvi Chitroda | github.com/JanviChitroda24
{#
  Calculate Relative Strength Index (RSI) — a momentum oscillator.
  RSI ranges from 0 to 100:
    > 70 = overbought (stock may be overvalued, potential sell signal)
    < 30 = oversold (stock may be undervalued, potential buy signal)
  
  Formula:
    RSI = 100 - (100 / (1 + RS))
    RS = Average Gain over N periods / Average Loss over N periods
  
  Args:
    price_column: column with closing prices
    window_size: lookback period (typically 14)
    partition_by: partition column (ticker)
    order_by: order column (trading_date)
  
  Note: This is a simplified RSI using SMA (simple moving average) of gains/losses.
  The classic Wilder RSI uses EMA, which requires recursive calculation not easily
  done in pure SQL. SMA-based RSI is standard for SQL implementations and
  directionally accurate.
  
  IMPORTANT: This macro will NOT compile in Snowflake as-is because Snowflake
  does not allow nested window functions (LAG inside AVG OVER). This file serves
  as formula documentation. The working implementation is in
  int_stock_returns (gain/loss split) + int_stock_metrics (RSI calculation),
  where the logic is split across two CTEs to avoid nesting.
  
  Usage:
    {{ calculate_rsi('close_price', 14, 'ticker', 'trading_date') }}
#}

{% macro calculate_rsi(price_column, window_size, partition_by, order_by) %}
    {# 
      Step 1 (in int_stock_returns): compute gain/loss per row
        gain = CASE WHEN price_change > 0 THEN price_change ELSE 0 END
        loss = CASE WHEN price_change < 0 THEN ABS(price_change) ELSE 0 END
      
      Step 2 (in int_stock_metrics): average over window and apply formula
        avg_gain = AVG(gain) OVER (... ROWS BETWEEN 13 PRECEDING AND CURRENT ROW)
        avg_loss = AVG(loss) OVER (... ROWS BETWEEN 13 PRECEDING AND CURRENT ROW)
        RSI = 100 - (100 / (1 + avg_gain / NULLIF(avg_loss, 0)))
    #}
    
    -- This macro is documentation only. See int_stock_metrics for the working implementation.
    null
{% endmacro %}
