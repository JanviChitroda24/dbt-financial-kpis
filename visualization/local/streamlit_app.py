# Author: Janvi Chitroda | github.com/JanviChitroda24
import streamlit as st
import pandas as pd
import os
from pathlib import Path
from dotenv import load_dotenv
from snowflake.snowpark import Session

# -- Page Config (MUST be first Streamlit call) --
st.set_page_config(page_title="Stock Analytics Dashboard", layout="wide")

# -- Load env vars from repo root .env --
env_path = Path(__file__).resolve().parents[4] / ".env"
load_dotenv(env_path)

# -- Snowpark Connection --
@st.cache_resource
def get_session():
    connection_params = {
        "account": os.getenv("SNOWFLAKE_ACCOUNT"),
        "user": os.getenv("SNOWFLAKE_USER"),
        "password": os.getenv("SNOWFLAKE_PASSWORD"),
        "role": os.getenv("SNOWFLAKE_ROLE"),
        "warehouse": os.getenv("SNOWFLAKE_WAREHOUSE"),
        "database": os.getenv("SNOWFLAKE_DATABASE"),
    }
    return Session.builder.configs(connection_params).create()

session = get_session()
st.title("📈 Stock Analytics Dashboard")
st.caption("Powered by dbt Financial KPIs — querying mart tables directly (Local Mode)")

# -- Sidebar --
st.sidebar.header("Filters")

# Get available tickers
tickers_df = session.sql("SELECT DISTINCT ticker FROM MARKET_DATA_DB.MARTS.DIM_COMPANY ORDER BY ticker").to_pandas()
all_tickers = tickers_df['TICKER'].tolist()
selected_tickers = st.sidebar.multiselect("Select Tickers", all_tickers, default=['NVDA', 'AAPL', 'MSFT', 'TSLA', 'META'])

# Get available sectors
sectors_df = session.sql("SELECT DISTINCT sector FROM MARKET_DATA_DB.MARTS.DIM_COMPANY ORDER BY sector").to_pandas()
all_sectors = sectors_df['SECTOR'].tolist()

# Date range
date_range = st.sidebar.selectbox("Date Range", ["Last 30 Days", "Last 90 Days", "Last 6 Months", "Last 1 Year", "All Time"], index=1)
date_map = {
    "Last 30 Days": 30,
    "Last 90 Days": 90,
    "Last 6 Months": 180,
    "Last 1 Year": 365,
    "All Time": 9999
}
days_back = date_map[date_range]

# -- Tabs --
tab1, tab2, tab3, tab4, tab5 = st.tabs(["📊 Price & Signals", "📉 Sector Comparison", "⚖️ Sharpe Ratio", "🎯 Alpha vs Benchmark", "⚡ Crossover Signals"])

# =====================
# TAB 1: Price & Signals
# =====================
with tab1:
    st.subheader("Daily Stock Performance & Trading Signals")
    
    if selected_tickers:
        ticker_list = "','".join(selected_tickers)
        
        perf_df = session.sql(f"""
            SELECT trading_date, ticker, close_price, rsi_14d, rsi_signal,
                   ma_30d, ma_200d, volatility_30d, trend_signal_short, volume
            FROM MARKET_DATA_DB.MARTS.FCT_DAILY_STOCK_PERFORMANCE
            WHERE ticker IN ('{ticker_list}')
              AND trading_date >= DATEADD(day, -{days_back}, CURRENT_DATE())
            ORDER BY trading_date DESC
        """).to_pandas()
        
        # Price chart
        st.markdown("**Close Price Trend**")
        price_pivot = perf_df.pivot_table(index='TRADING_DATE', columns='TICKER', values='CLOSE_PRICE')
        st.line_chart(price_pivot)
        
        # RSI chart
        st.markdown("**RSI (14-Day) — Overbought > 70 | Oversold < 30**")
        rsi_pivot = perf_df.pivot_table(index='TRADING_DATE', columns='TICKER', values='RSI_14D')
        st.line_chart(rsi_pivot)
        
        # Current signals table
        st.markdown("**Current Trading Signals (Latest Date)**")
        latest = perf_df[perf_df['TRADING_DATE'] == perf_df['TRADING_DATE'].max()]
        signal_cols = ['TICKER', 'CLOSE_PRICE', 'RSI_14D', 'RSI_SIGNAL', 'TREND_SIGNAL_SHORT', 'VOLATILITY_30D']
        st.dataframe(latest[signal_cols].sort_values('TICKER'), hide_index=True, use_container_width=True)
    else:
        st.warning("Select at least one ticker from the sidebar.")

# =====================
# TAB 2: Sector Comparison
# =====================
with tab2:
    st.subheader("Sector-Level Performance")
    
    sector_df = session.sql(f"""
        SELECT trading_date, sector, avg_sector_return_pct, sector_dispersion,
               avg_sector_rsi, sector_momentum, stock_count,
               bullish_count, bearish_count
        FROM MARKET_DATA_DB.MARTS.FCT_SECTOR_COMPARISON
        WHERE trading_date >= DATEADD(day, -{days_back}, CURRENT_DATE())
        ORDER BY trading_date DESC
    """).to_pandas()
    
    # Sector return trend
    st.markdown("**Average Daily Return by Sector**")
    sector_pivot = sector_df.pivot_table(index='TRADING_DATE', columns='SECTOR', values='AVG_SECTOR_RETURN_PCT')
    st.line_chart(sector_pivot)
    
    # Latest sector snapshot
    st.markdown("**Current Sector Snapshot (Latest Date)**")
    latest_sector = sector_df[sector_df['TRADING_DATE'] == sector_df['TRADING_DATE'].max()]
    st.dataframe(
        latest_sector[['SECTOR', 'AVG_SECTOR_RETURN_PCT', 'SECTOR_DISPERSION', 'AVG_SECTOR_RSI', 
                       'SECTOR_MOMENTUM', 'BULLISH_COUNT', 'BEARISH_COUNT']].sort_values('AVG_SECTOR_RETURN_PCT', ascending=False),
        hide_index=True, use_container_width=True
    )

# =====================
# TAB 3: Sharpe Ratio
# =====================
with tab3:
    st.subheader("Risk-Adjusted Returns (Sharpe Ratio)")
    
    sharpe_df = session.sql(f"""
        SELECT s.ticker, c.company_name, c.sector, s.month_start,
               s.annualized_sharpe, s.sharpe_rating, s.avg_daily_return, s.stddev_daily_return
        FROM MARKET_DATA_DB.MARTS.FCT_SHARPE_RATIO s
        JOIN MARKET_DATA_DB.MARTS.DIM_COMPANY c ON s.ticker = c.ticker
        WHERE s.month_start >= DATEADD(day, -{days_back}, CURRENT_DATE())
        ORDER BY s.month_start DESC, s.annualized_sharpe DESC
    """).to_pandas()
    
    # Latest month Sharpe ranking
    st.markdown("**Sharpe Ratio Ranking (Latest Month)**")
    latest_month = sharpe_df[sharpe_df['MONTH_START'] == sharpe_df['MONTH_START'].max()]
    st.dataframe(
        latest_month[['TICKER', 'COMPANY_NAME', 'SECTOR', 'ANNUALIZED_SHARPE', 'SHARPE_RATING']].sort_values('ANNUALIZED_SHARPE', ascending=False),
        hide_index=True, use_container_width=True
    )
    
    # Sharpe trend for selected tickers
    if selected_tickers:
        st.markdown("**Sharpe Ratio Trend (Selected Tickers)**")
        ticker_sharpe = sharpe_df[sharpe_df['TICKER'].isin(selected_tickers)]
        sharpe_pivot = ticker_sharpe.pivot_table(index='MONTH_START', columns='TICKER', values='ANNUALIZED_SHARPE')
        st.line_chart(sharpe_pivot)

# =====================
# TAB 4: Alpha vs Benchmark
# =====================
with tab4:
    st.subheader("Stock vs Sector Benchmark (Alpha)")
    
    alpha_df = session.sql(f"""
        SELECT ticker, sector, month_start, cumulative_monthly_return,
               benchmark_monthly_return, monthly_alpha, alpha_signal, benchmark_etf
        FROM MARKET_DATA_DB.MARTS.FCT_STOCK_VS_BENCHMARK
        WHERE month_start >= DATEADD(day, -{days_back}, CURRENT_DATE())
        ORDER BY month_start DESC, monthly_alpha DESC
    """).to_pandas()
    
    # Latest month alpha ranking
    st.markdown("**Alpha Ranking — Latest Month (Stock Return vs Sector ETF)**")
    latest_alpha = alpha_df[alpha_df['MONTH_START'] == alpha_df['MONTH_START'].max()]
    st.dataframe(
        latest_alpha[['TICKER', 'SECTOR', 'CUMULATIVE_MONTHLY_RETURN', 'BENCHMARK_MONTHLY_RETURN', 
                      'MONTHLY_ALPHA', 'ALPHA_SIGNAL', 'BENCHMARK_ETF']].sort_values('MONTHLY_ALPHA', ascending=False),
        hide_index=True, use_container_width=True
    )
    
    # Alpha trend for selected tickers
    if selected_tickers:
        st.markdown("**Monthly Alpha Trend (Selected Tickers)**")
        ticker_alpha = alpha_df[alpha_df['TICKER'].isin(selected_tickers)]
        alpha_pivot = ticker_alpha.pivot_table(index='MONTH_START', columns='TICKER', values='MONTHLY_ALPHA')
        st.line_chart(alpha_pivot)

# =====================
# TAB 5: Crossover Signals
# =====================
with tab5:
    st.subheader("Golden Cross & Death Cross Events")
    
    st.markdown("**Golden Cross** = 30d MA crosses above 200d MA (Bullish)")
    st.markdown("**Death Cross** = 30d MA crosses below 200d MA (Bearish)")
    
    crossover_df = session.sql("""
        SELECT c.signal_date, c.ticker, d.company_name, d.sector,
               c.close_price, c.ma_30d, c.ma_200d,
               c.signal_type, c.ma_spread_pct
        FROM MARKET_DATA_DB.MARTS.FCT_CROSSOVER_SIGNALS c
        JOIN MARKET_DATA_DB.MARTS.DIM_COMPANY d ON c.ticker = d.ticker
        ORDER BY c.signal_date DESC
    """).to_pandas()

    # Summary metrics (Snowflake → pandas column names are uppercase)
    total_golden = len(crossover_df[crossover_df['SIGNAL_TYPE'] == 'Golden Cross'])
    total_death = len(crossover_df[crossover_df['SIGNAL_TYPE'] == 'Death Cross'])

    st.metric("🟢 Total Golden Crosses", total_golden)
    st.metric("🔴 Total Death Crosses", total_death)
    st.metric("📊 Total Signals", len(crossover_df))

    # Filter by signal type
    signal_filter = st.radio("Filter by Signal", ["All", "Golden Cross", "Death Cross"], horizontal=True)

    filtered_df = crossover_df.copy()
    if signal_filter != "All":
        filtered_df = filtered_df[filtered_df['SIGNAL_TYPE'] == signal_filter]

    # Recent signals table
    st.markdown("**All Crossover Events**")
    st.dataframe(
        filtered_df[['SIGNAL_DATE', 'TICKER', 'COMPANY_NAME', 'SECTOR', 'SIGNAL_TYPE',
                     'CLOSE_PRICE', 'MA_30D', 'MA_200D', 'MA_SPREAD_PCT']],
        hide_index=True, use_container_width=True
    )

    # Signals per ticker
    st.markdown("**Signals by Ticker**")
    ticker_signals = crossover_df.groupby(['TICKER', 'SIGNAL_TYPE']).size().reset_index(name='COUNT')
    ticker_pivot = ticker_signals.pivot_table(index='TICKER', columns='SIGNAL_TYPE', values='COUNT', fill_value=0)
    st.bar_chart(ticker_pivot)

# -- Footer --
st.divider()
st.caption("Data pipeline: Yahoo Finance → Snowflake (raw) → dbt (staging → intermediate → marts) → Streamlit")
st.caption("Built by Janvi Chitroda | Project 02: dbt Financial KPIs")