{% docs __overview__ %}

# Stock Analytics — dbt Project

This dbt project transforms raw stock market data (25 tickers, 2020–2026)
into a governed, tested analytics layer with financial KPIs.

## Architecture

**Staging** → **Intermediate** → **Marts**

| Layer | Purpose | Materialization |
|-------|---------|-----------------|
| Staging | Clean, deduplicate, type-cast raw data | View |
| Intermediate | Calculate returns, rolling metrics, RSI | View |
| Marts | Business-ready fact/dim tables with signals | Table |

## Key Financial Metrics

- **RSI (14-day)**: Momentum oscillator. >70 = overbought, <30 = oversold
- **Bollinger Bands (20-day)**: Volatility indicator. Price near upper = potentially overbought
- **Sharpe Ratio**: Risk-adjusted return. >1 = good, >2 = excellent
- **Moving Averages**: 7/30/200-day trend indicators
- **30-day Volatility**: Standard deviation of daily returns

## Data Quality

Custom tests enforce business rules:
- No duplicate active SCD-2 records (entity integrity)
- No negative prices (data corruption check)
- RSI constrained to 0–100 (mathematical validity)
- Bollinger upper ≥ mid ≥ lower (mathematical validity)
- Daily returns within ±50% (anomaly detection)

## SCD-2 History

Company metadata is tracked via dbt snapshots. Query point-in-time state:

```
SELECT * FROM snap_company_metadata
WHERE ticker = 'NVDA'
AND dbt_valid_from <= '2024-06-01'
AND (dbt_valid_to > '2024-06-01' OR dbt_valid_to IS NULL);
```

{% enddocs %}
