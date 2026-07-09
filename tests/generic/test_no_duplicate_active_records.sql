-- Author: Janvi Chitroda | github.com/JanviChitroda24
{#
  Custom generic test: No entity should have two "current" records simultaneously.
  
  This is the #1 bug in SCD-2 implementations — if the snapshot runs twice
  without proper invalidation, you can end up with two rows where 
  dbt_valid_to IS NULL for the same entity. Downstream queries that filter
  on dbt_valid_to IS NULL would return duplicate rows, inflating counts
  and breaking reports.
  
  At CCI, I built this exact test on our reference data platform.
  When multiple vendor feeds arrived close together, the SCD-2 logic
  could create two "current" versions of the same entity. This test
  catches that before it reaches downstream.
  
  Usage in schema.yml:
    tests:
      - no_duplicate_active_records:
          unique_key: 'ticker'
          valid_to_column: 'dbt_valid_to'
  
  The test PASSES if zero rows are returned (no duplicates).
  The test FAILS if any rows are returned (duplicates found).
#}

{% test no_duplicate_active_records(model, unique_key, valid_to_column) %}

with active_records as (
    select
        {{ unique_key }},
        count(*) as active_count
    from {{ model }}
    where {{ valid_to_column }} is null
    group by {{ unique_key }}
    having count(*) > 1
)

select * from active_records

{% endtest %}
