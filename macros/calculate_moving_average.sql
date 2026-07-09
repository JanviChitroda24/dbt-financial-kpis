-- Author: Janvi Chitroda | github.com/JanviChitroda24
{# 
  Calculate a moving average over a specified window.
  
  Args:
    column: the column to average (e.g., 'close_price')
    window_size: number of rows in the window (e.g., 7, 30, 200)
    partition_by: column to partition by (e.g., 'ticker')
    order_by: column to order by (e.g., 'trading_date')
  
  Returns:
    A SQL expression for the moving average, rounded to 4 decimal places.
    Returns NULL if fewer than window_size rows are available.
  
  Usage:
    {{ calculate_moving_average('close_price', 30, 'ticker', 'trading_date') }}
#}

{% macro calculate_moving_average(column, window_size, partition_by, order_by) %}
    case
        when count({{ column }}) over (
            partition by {{ partition_by }}
            order by {{ order_by }}
            rows between {{ window_size - 1 }} preceding and current row
        ) >= {{ window_size }}
        then round(
            avg({{ column }}) over (
                partition by {{ partition_by }}
                order by {{ order_by }}
                rows between {{ window_size - 1 }} preceding and current row
            ), 4
        )
        else null
    end
{% endmacro %}
