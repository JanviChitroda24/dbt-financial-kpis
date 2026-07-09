# 📊 dbt Financial KPIs: Stock Analytics Pipeline

A production-grade dbt project that transforms raw stock market data into a governed, tested analytics layer with financial KPIs. Built on Snowflake with 25 tickers, 5+ years of daily OHLCV data.

**This is not a tutorial project.** It features incremental models, SCD-2 snapshots, custom Jinja macros, 53 automated tests (including custom generic + business logic tests), reusable seed-based benchmarks, audit logging, and a 5-tab interactive Streamlit dashboard.

---

## Architecture

```
Yahoo Finance → Snowflake (Raw) → dbt (Staging → Intermediate → Marts) → Streamlit Dashboard
```

```mermaid
graph LR
    subgraph Sources
        A[raw_stock_prices<br/>39,772 rows]
        B[raw_company_metadata<br/>25 rows]
    end

    subgraph "Staging (Views)"
        C[stg_stock_prices<br/>Dedup + type cast + flags]
        D[stg_company_metadata<br/>Clean + market cap tier]
    end

    subgraph "Snapshots"
        E[snap_company_metadata<br/>SCD-2 check strategy]
    end

    subgraph "Intermediate (Views)"
        F[int_stock_returns<br/>Daily returns + gain/loss]
        G[int_stock_metrics<br/>RSI, Bollinger, MAs, volatility]
        H[int_missing_trading_days<br/>Date spine gap detection]
    end

    subgraph "Marts (Tables)"
        I[dim_company<br/>Dimension + SCD-2 history]
        J[fct_daily_stock_performance<br/>INCREMENTAL - all KPIs]
        K[fct_sector_comparison<br/>Sector aggregates]
        L[fct_sharpe_ratio<br/>Risk-adjusted returns]
        M[fct_stock_vs_benchmark<br/>Alpha vs sector ETF]
        N[fct_crossover_signals<br/>Golden/Death Cross events]
    end

    subgraph "Seeds"
        O[sector_benchmarks<br/>S&P 500 sector ETF returns]
    end

    subgraph "Consumers (Exposures)"
        P[Executive Dashboard]
        Q[Risk Analysis Report]
        R[Sector Rotation Analysis]
    end

    A --> C
    B --> D
    B --> E
    C --> F --> G
    C --> H
    D --> I
    E --> I
    G --> J
    I --> J
    J --> K
    J --> L
    J --> N
    J --> M
    O --> M
    J --> P
    I --> P
    L --> Q
    M --> Q
    K --> R
    M --> R
```

Mermaid source (edit or export PNG from [mermaid.live](https://mermaid.live)): [`diagrams/architecture_pipeline.mmd`](diagrams/architecture_pipeline.mmd)

### Architecture diagram (exported PNG)

The same LR pipeline as embedded Mermaid above, exported for docs and slideshows:

![Architecture pipeline: sources through marts to consumers](diagrams/architecture_pipeline.png)

### dbt lineage graph (`dbt docs`)

Lineage captured from **`dbt docs generate`** → **docs** UI (shows models, sources, exposures, snapshots, tests):

![dbt lineage graph from dbt Docs](diagrams/dbt_lineage.png)

---

## Key Financial Metrics

| Metric | Formula | What It Tells You |
|--------|---------|-------------------|
| **RSI (14-day)** | 100 - (100 / (1 + avg_gain/avg_loss)) | Momentum: >70 overbought, <30 oversold |
| **Bollinger Bands** | 20d MA ± 2σ | Volatility envelope around price |
| **Sharpe Ratio** | (avg_return / std_return) × √252 | Risk-adjusted return: >1 good, >2 excellent |
| **Alpha** | Stock return - benchmark return | Outperformance vs sector ETF |
| **Golden Cross** | 30d MA crosses above 200d MA | Bullish technical signal |
| **Death Cross** | 30d MA crosses below 200d MA | Bearish technical signal |
| **Moving Averages** | 7/30/200-day SMA | Short, medium, long-term trends |
| **30-day Volatility** | Rolling stddev of daily returns | Risk measurement |

---

## Design Decisions

### Why incremental materialization on the fact table?
`fct_daily_stock_performance` uses `incremental` with `merge` strategy. On a daily run, instead of rebuilding 39,772 rows, it processes only new rows (typically ~25). At production scale with millions of rows, this is the difference between a 30-minute run and a 5-second run.

### Why SCD-2 with check strategy instead of timestamp?
The raw company metadata table doesn't have a reliable `updated_at` column. The `check` strategy compares actual column values between runs, and if sector or market cap changes, it creates a new historical record. This is more robust than relying on timestamps that may not update.

### Why NULL instead of partial-window moving averages?
A "30-day moving average" computed from 5 days of data is misleading. Our macros return NULL until the full window is available. This prevents analysts from drawing conclusions on insufficient data.

### Why RSI uses SMA instead of Wilder's EMA?
SQL doesn't support recursive calculations natively. Our RSI uses simple moving average of gains/losses, which is directionally accurate but may differ by 1-3 points from platforms like Bloomberg. The two-CTE pattern (gains/losses in one CTE, averaging in another) avoids Snowflake's nested window function limitation.

### Why flag at staging, filter at intermediate?
Invalid prices and inverted high/low ranges are flagged in staging but not removed. The intermediate layer filters them out. This preserves the full audit trail. You can always query staging to see what was excluded and why.

---

## Test Coverage: 53 Tests

| Category | Count | Examples |
|----------|-------|---------|
| Schema (not_null, unique) | ~20 | Primary keys, required fields |
| dbt_utils (range, compound unique, relationships) | 8 | close_price > 0, RSI 0-100, no future dates, referential integrity |
| Accepted values | 5 | RSI signal, sector momentum, alpha signal, crossover type |
| Singular (business logic) | 6 | No negative prices, high ≥ low, valid returns ±50%, volume > 0 |
| Custom generic (SCD-2) | 1 | No duplicate active records in snapshot |
| Source freshness | 2 | Warn after 2 days, error after 7 |
| Missing data (gap detection) | 3 | Date spine identifies holidays vs unexpected gaps |

The custom generic test `no_duplicate_active_records` catches the #1 SCD-2 bug: two "current" rows for the same entity. This is the same pattern that caught a real bug during my internship at CCI.

---

## Streamlit Dashboard

Interactive 5-tab dashboard (local Snowpark and Snowflake Streamlit) querying mart tables directly.

| Tab | What It Shows |
|-----|---------------|
| Price & Signals | Close price trends, RSI chart, current trading signals |
| Sector Comparison | Daily return by sector, momentum, dispersion |
| Sharpe Ratio | Risk-adjusted return ranking, trend over time |
| Alpha vs Benchmark | Stock return vs sector ETF, outperformance ranking |
| Crossover Signals | Golden Cross / Death Cross events, counts by ticker |

Sample outputs (see `diagrams/` for more numbered screenshots):

### Tab 1: Price & signals

![Streamlit: Price & Signals](diagrams/01_streamlit_price_signals.png)

### Tab 2: Sector comparison

![Streamlit: Sector comparison](diagrams/03_streamlit_sector_comparison.png)

### Tab 4: Alpha vs sector benchmark

![Streamlit: Alpha vs benchmark](diagrams/06_streamlit_alpha_benchmark_1.png)

### Tab 5: Golden Cross / Death Cross

![Streamlit: Crossover signals](diagrams/09_streamlit_crossover_2.png)

Additional captures for **Sharpe** and **Alpha** tab variants live in `diagrams/` (`04_`, `05_`, `07_`).

---

## Project Artifacts

| Artifact | Count |
|----------|-------|
| dbt models | 11 (2 staging + 3 intermediate + 6 marts) |
| Jinja macros | 6 (moving avg, stddev, RSI docs, date spine, custom schema, audit) |
| SCD-2 snapshot | 1 (3-version demo: Technology → AI → Technology) |
| Seeds | 1 (sector ETF benchmarks) |
| Tests | 53 passing |
| Exposures | 3 (dashboard, risk report, sector analysis) |
| Analysis queries | 7 (point-in-time + analytics patterns) |
| Streamlit tabs | 5 |
| Materialization types | 3 (view, table, incremental) |
| Audit logging | Post-hook on all mart tables |

---

## How to Run

### Prerequisites

- Snowflake account with `ACCOUNTADMIN` role
- Python 3.11+ with dbt-snowflake installed
- Raw tables loaded (see Project 01)

### Setup

```bash
# Clone and navigate
git clone https://github.com/JanviChitroda24/data-engineering-portfolio.git
cd data-engineering-portfolio/02-dbt-financial-kpis/stock_analytics

# Load environment variables
source ../../.env && export SNOWFLAKE_ACCOUNT SNOWFLAKE_USER SNOWFLAKE_PASSWORD SNOWFLAKE_ROLE SNOWFLAKE_WAREHOUSE SNOWFLAKE_DATABASE

# Install dependencies
dbt deps
```

### Full Pipeline Run

```bash
dbt seed                          # Load sector benchmarks
dbt snapshot                      # SCD-2 snapshot
dbt run --full-refresh            # Build all models
dbt test                          # Run all 53 tests
dbt source freshness              # Check source staleness
dbt docs generate && dbt docs serve  # Browse documentation
```

### Daily Incremental Run (Production Pattern)

```bash
dbt seed                          # Refresh benchmarks if updated
dbt snapshot                      # Capture metadata changes
dbt run                           # Only new rows via incremental
dbt test                          # Validate data quality
```

### Run Streamlit Dashboard Locally

```bash
pip install streamlit snowflake-snowpark-python python-dotenv
streamlit run visualization/local/streamlit_app.py
```

---

## Folder Structure

```
stock_analytics/
├── analyses/                      # Reference queries (compiled, not executed)
│   ├── point_in_time_lookup.sql   # SCD-2 point-in-time patterns
│   └── sample_analytics_queries.sql  # 5 analytics query patterns
├── diagrams/                      # Pipeline, lineage, dashboard screenshots
│   ├── architecture_pipeline.mmd
│   ├── architecture_pipeline.png
│   ├── dbt_lineage.png
│   └── 01_ … 09_streamlit_*.png   # README uses 01, 03, 06, 09, rest optional
├── docs/
│   └── DATA_DICTIONARY.md         # Full column definitions + business rules
├── macros/
│   ├── calculate_moving_average.sql
│   ├── calculate_standard_deviation.sql
│   ├── calculate_rsi.sql          # Formula documentation (working impl in int_stock_metrics)
│   ├── generate_date_spine.sql
│   ├── generate_schema_name.sql   # Custom schema override
│   └── create_audit_table.sql     # Run-operation for audit logging
├── models/
│   ├── staging/                   # Views: clean, dedup, type-cast
│   ├── intermediate/              # Views: returns, metrics, gap detection
│   └── marts/                     # Tables: fact/dim + exposures
├── seeds/
│   └── sector_benchmarks.csv      # S&P 500 sector ETF benchmark returns
├── snapshots/
│   └── snap_company_metadata.sql  # SCD-2 with check strategy
├── tests/
│   ├── generic/                   # Custom: no_duplicate_active_records
│   └── singular/                  # 6 business logic validators
├── visualization/
│   ├── snowflake/                 # Streamlit app (Snowflake native)
│   └── local/                     # Streamlit app (local Snowpark)
├── dbt_project.yml                # Tags, meta, post-hooks, schema config
└── packages.yml                   # dbt_utils
```

---

## Connection to Professional Experience

**CCI Internship (SCD-2 + Data Quality):** Built a reference data platform using Dagster with SCD-2 tracking across vendor tables. The custom generic test in this project (`no_duplicate_active_records`) directly maps to a real bug I caught at CCI: multiple vendor feeds creating duplicate "current" records.

**TCS (Data Quality at Scale):** Implemented multi-layered validation on revenue assurance pipelines. The staging-level flags + intermediate-level filtering pattern in this project mirrors the approach that reduced production errors by ~40% at TCS.

---

## Tech Stack

| Component | Technology |
|-----------|-----------|
| Warehouse | Snowflake (trial account) |
| Transformation | dbt-core 1.11.9 + dbt-snowflake 1.11.4 |
| Testing | dbt tests + dbt_utils 1.3.3 |
| Visualization | Streamlit (Snowflake native + local) |
| Version Control | Git + GitHub |
| Data Source | Yahoo Finance (25 tickers, 2020–2026) |

---

## License
All rights reserved. See [LICENSE](LICENSE) for usage terms.

---

*Built by [Janvi Chitroda](https://github.com/JanviChitroda24), Data Engineer | Northeastern University*
