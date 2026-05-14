{#
  Calculate rolling standard deviation over a specified window.
  Used for volatility calculations.
  
  Args:
    column: the column to calculate std dev on (e.g., 'daily_return_pct')
    window_size: number of rows in the window
    partition_by: partition column
    order_by: order column
  
  Usage:
    {{ calculate_rolling_stddev('daily_return_pct', 30, 'ticker', 'trading_date') }}
#}

{% macro calculate_rolling_stddev(column, window_size, partition_by, order_by) %}
    case
        when count({{ column }}) over (
            partition by {{ partition_by }}
            order by {{ order_by }}
            rows between {{ window_size - 1 }} preceding and current row
        ) >= {{ window_size }}
        then round(
            stddev({{ column }}) over (
                partition by {{ partition_by }}
                order by {{ order_by }}
                rows between {{ window_size - 1 }} preceding and current row
            ), 4
        )
        else null
    end
{% endmacro %}
