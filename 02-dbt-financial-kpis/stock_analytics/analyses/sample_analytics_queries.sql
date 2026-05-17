-- ============================================================
-- Sample Analytics Queries for the Stock Analytics dbt Project
-- These demonstrate the kind of analysis the marts layer enables
-- ============================================================


-- 1. Which stocks are currently overbought or oversold?
SELECT 
    ticker, company_name, sector, close_price,
    rsi_14d, rsi_signal, trend_signal_short
FROM {{ ref('fct_daily_stock_performance') }}
WHERE trading_date = (
    SELECT MAX(trading_date) 
    FROM {{ ref('fct_daily_stock_performance') }}
)
AND rsi_signal IN ('Overbought', 'Oversold')
ORDER BY rsi_14d DESC;


-- 2. Sector performance ranking for the last 30 days
SELECT 
    sector,
    stock_count,
    ROUND(AVG(avg_sector_return_pct), 4) as avg_30d_return,
    ROUND(AVG(sector_dispersion), 4) as avg_dispersion,
    ROUND(AVG(avg_sector_rsi), 2) as avg_rsi,
    MODE(sector_momentum) as dominant_momentum
FROM {{ ref('fct_sector_comparison') }}
WHERE trading_date >= DATEADD(day, -30, CURRENT_DATE())
GROUP BY sector, stock_count
ORDER BY avg_30d_return DESC;


-- 3. Best risk-adjusted performers (highest Sharpe ratio, recent quarter)
SELECT 
    s.ticker,
    c.company_name,
    c.sector,
    s.annualized_sharpe,
    s.sharpe_rating,
    s.avg_daily_return,
    s.stddev_daily_return
FROM {{ ref('fct_sharpe_ratio') }} s
JOIN {{ ref('dim_company') }} c ON s.ticker = c.ticker
WHERE s.month_start >= DATEADD(month, -3, CURRENT_DATE())
ORDER BY s.annualized_sharpe DESC NULLS LAST
LIMIT 10;


-- 4. Stocks trading outside their Bollinger Bands (potential breakout)
SELECT 
    ticker, company_name, trading_date,
    close_price, bollinger_upper, bollinger_lower,
    bollinger_pct_b,
    CASE
        WHEN close_price > bollinger_upper THEN 'Above Upper Band'
        WHEN close_price < bollinger_lower THEN 'Below Lower Band'
    END as band_breach
FROM {{ ref('fct_daily_stock_performance') }}
WHERE trading_date >= DATEADD(day, -5, (
    SELECT MAX(trading_date) FROM {{ ref('fct_daily_stock_performance') }}
))
AND (close_price > bollinger_upper OR close_price < bollinger_lower)
AND bollinger_upper IS NOT NULL
ORDER BY trading_date DESC, ticker;


-- 5. Volatility clustering: stocks with increasing volatility
SELECT 
    a.ticker, 
    c.company_name,
    a.volatility_30d as current_vol,
    b.volatility_30d as vol_30_days_ago,
    ROUND(a.volatility_30d - b.volatility_30d, 4) as vol_change
FROM {{ ref('fct_daily_stock_performance') }} a
JOIN {{ ref('fct_daily_stock_performance') }} b 
    ON a.ticker = b.ticker 
    AND b.trading_date = DATEADD(day, -30, a.trading_date)
JOIN {{ ref('dim_company') }} c ON a.ticker = c.ticker
WHERE a.trading_date = (
    SELECT MAX(trading_date) FROM {{ ref('fct_daily_stock_performance') }}
)
AND a.volatility_30d IS NOT NULL 
AND b.volatility_30d IS NOT NULL
ORDER BY vol_change DESC;
