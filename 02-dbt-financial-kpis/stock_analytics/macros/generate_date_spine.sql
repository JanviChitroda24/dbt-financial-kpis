{#
  Generate a continuous date spine between two dates.
  Useful for identifying missing trading dates (weekends vs actual gaps).
  
  Args:
    start_date: beginning date (string or date expression)
    end_date: ending date (string or date expression)
  
  Usage:
    {{ generate_date_spine("'2020-01-01'", "current_date()") }}
#}

{% macro generate_date_spine(start_date, end_date) %}
    with date_spine as (
        select
            dateadd(day, seq4(), {{ start_date }}::date) as calendar_date
        from table(generator(rowcount => 3650))
    )
    select calendar_date
    from date_spine
    where calendar_date <= {{ end_date }}::date
{% endmacro %}
