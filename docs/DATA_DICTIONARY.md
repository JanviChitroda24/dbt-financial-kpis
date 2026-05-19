# Data Dictionary — Stock Analytics

## Overview

This document defines every metric, column, and business rule in the Stock Analytics dbt project.
It is the single source of truth for what each metric means, how it is calculated, and known limitations.

**Data scope:** 25 stock tickers, daily OHLCV data from 2020 through May 2026
**Source:** Yahoo Finance via Project 01 Snowflake pipeline
**Refresh frequency:** Batch (manual load via Python script + Snowflake stream/task)

---

## Fact Tables

### fct_daily_stock_performance
**Grain:** One row per ticker per trading date
**Materialization:** Table
**Purpose:** Central analytics table — what a BI tool or analyst queries

| Column | Type | Description | Source | Business Rule |
|--------|------|-------------|--------|---------------|
| trading_date | DATE | Trading day | raw_stock_prices.date | Excludes weekends/holidays (no rows exist for non-trading days) |
| ticker | VARCHAR | Stock symbol (e.g., NVDA) | raw_stock_prices.ticker | Must exist in dim_company |
| company_name | VARCHAR | Full legal name | dim_company | Joined from dimension |
| sector | VARCHAR | GICS sector | dim_company | Current value (for historical, use snapshot) |
| close_price | FLOAT | End-of-day price | raw_stock_prices.close | Must be > 0. Rounded to 2 decimal places |
| daily_return_pct | FLOAT | Day-over-day % change | Calculated | NULL for first day per ticker. Formula: (close - prev_close) / prev_close × 100 |
| ma_7d | FLOAT | 7-day simple moving avg | Calculated | NULL until 7 data points exist. Uses ROWS not RANGE (counts trading days, not calendar days) |
| ma_30d | FLOAT | 30-day simple moving avg | Calculated | Same NULL behavior as ma_7d |
| ma_200d | FLOAT | 200-day simple moving avg | Calculated | NULL for first ~10 months of data |
| volatility_30d | FLOAT | 30-day rolling std dev of returns | Calculated | Higher = more volatile. NULL until 30 data points |
| volume_ratio_30d | FLOAT | Today's volume / 30-day avg | Calculated | >1 = above-average activity. Useful for detecting unusual interest |
| rsi_14d | FLOAT | 14-day Relative Strength Index | Calculated | Range: 0–100. >70 = overbought, <30 = oversold. Uses SMA method (not Wilder EMA) |
| bollinger_upper | FLOAT | Upper Bollinger Band | Calculated | 20-day MA + 2× std dev |
| bollinger_mid | FLOAT | Middle Bollinger Band | Calculated | 20-day simple moving average |
| bollinger_lower | FLOAT | Lower Bollinger Band | Calculated | 20-day MA - 2× std dev |
| bollinger_pct_b | FLOAT | %B position within bands | Calculated | 0 = at lower, 1 = at upper, >1 = above upper band |
| rsi_signal | VARCHAR | RSI interpretation | Derived | Values: Overbought, Oversold, Neutral |
| trend_signal_short | VARCHAR | Short-term trend | Derived | Bullish if MA7 > MA30, Bearish if MA7 < MA30 |
| trend_signal_long | VARCHAR | Long-term trend | Derived | Above/Below 200-day MA |

### fct_sharpe_ratio
**Grain:** One row per ticker per month
**Materialization:** Table
**Purpose:** Risk-adjusted return metric for comparing stock performance

| Column | Type | Description | Business Rule |
|--------|------|-------------|---------------|
| ticker | VARCHAR | Stock symbol | Must exist in dim_company |
| month_start | DATE | First day of month | date_trunc('month', trading_date) |
| trading_days | INT | Trading days in month | Minimum 15 required (months with fewer are excluded) |
| avg_daily_return | FLOAT | Mean daily return % | Rounded to 6 decimal places |
| stddev_daily_return | FLOAT | Std dev of daily returns | Rounded to 6 decimal places |
| daily_sharpe | FLOAT | Daily Sharpe ratio | Formula: avg_daily_return / stddev_daily_return |
| annualized_sharpe | FLOAT | Annualized Sharpe | Formula: daily_sharpe × √252. Risk-free rate assumed 0 |
| sharpe_rating | VARCHAR | Human-readable rating | Excellent (>2), Good (>1), Below Average (>0), Negative (<0) |

### fct_sector_comparison
**Grain:** One row per sector per trading date
**Materialization:** Table
**Purpose:** Cross-sector performance comparison

| Column | Type | Description | Business Rule |
|--------|------|-------------|---------------|
| sector | VARCHAR | GICS sector name | Grouped from dim_company |
| stock_count | INT | Tickers in sector on this date | Count of distinct tickers with non-null returns |
| avg_sector_return_pct | FLOAT | Equal-weighted avg return | Average of all stocks in sector, NOT market-cap weighted |
| median_sector_return_pct | FLOAT | Median return | More robust to outliers than average |
| sector_dispersion | FLOAT | Cross-stock return spread | Higher = stocks moving in different directions |
| avg_sector_rsi | FLOAT | Average RSI across sector | May mask individual extremes |
| sector_momentum | VARCHAR | Overall sector direction | Bullish if more stocks have MA7 > MA30 than vice versa |

---

## Dimension Tables

### dim_company
**Grain:** One row per ticker (current state)
**Materialization:** Table
**Purpose:** Company reference data with SCD-2 change tracking metadata

| Column | Type | Description | Business Rule |
|--------|------|-------------|---------------|
| ticker | VARCHAR | Primary key | Unique, not null |
| market_cap_tier | VARCHAR | Size classification | Mega (>$200B), Large (>$10B), Mid (>$2B), Small (>$300M), Micro |
| metadata_versions | INT | SCD-2 history count | 1 = never changed since tracking began |
| has_metadata_changes | BOOLEAN | Change flag | True if metadata_versions > 1 |

---

## SCD-2 Snapshot

### snap_company_metadata
**Strategy:** check (compares actual column values, not timestamps)
**Tracked columns:** sector, industry, market_cap, company_name
**Purpose:** Full history of company metadata changes, queryable at any point in time

**Point-in-time query pattern:**
```sql
SELECT * FROM snap_company_metadata
WHERE ticker = 'NVDA'
  AND dbt_valid_from <= '2024-06-01'
  AND (dbt_valid_to > '2024-06-01' OR dbt_valid_to IS NULL);
```

**Demo history:** NVDA shows 3 versions (Technology → AI → Technology) created via simulated sector changes.

---

## Edge Cases & Known Limitations

1. **RSI uses SMA, not Wilder EMA**: Classic RSI uses exponential smoothing. Our SQL implementation uses simple moving average of gains/losses, which is directionally accurate but may differ by 1-3 points from financial platforms like Bloomberg or TradingView.

2. **Moving averages use ROWS, not RANGE**: We count trading days (physical rows), not calendar days. A "30-day MA" means 30 trading days (~6 calendar weeks). This is standard for financial analysis.

3. **Risk-free rate = 0 in Sharpe ratio**: In practice, the 3-month T-bill rate should be subtracted from returns. We simplify for this project. Effect: Sharpe ratios are slightly overstated for all stocks equally.

4. **Sector comparison is equal-weighted**: Each stock counts equally regardless of market cap. A cap-weighted approach would give AAPL ($3T) more influence than AXP ($150B) in the same sector. Equal-weighting is simpler but less representative of actual sector behavior.

5. **Volume data may include after-hours**: Yahoo Finance volume figures may include pre-market and after-hours trading, which inflates volume relative to exchange-only sources.

6. **BRK-B ticker contains a hyphen**: This can cause issues in some SQL contexts. Staging handles it correctly, but downstream consumers should be aware.

7. **First row per ticker has NULL returns**: By definition, the first trading day for each ticker has no previous close, so daily_return_pct, gain, loss, and all downstream metrics that depend on returns are NULL. This is correct behavior, not missing data.

---

## Test Coverage Summary

| Test Category | Count | What It Catches |
|---------------|-------|-----------------|
| Schema (not_null, unique) | ~17 | Missing data, duplicate records |
| Accepted values | 3 | Invalid signal categories |
| Business logic (singular) | 6 | Negative prices, invalid RSI, band ordering, extreme returns, zero volume |
| Custom generic (SCD-2) | 1 | Duplicate active records in snapshot |
| Source freshness | 2 | Stale upstream data |
| **Total** | **~31** | |
