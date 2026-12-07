# Deriv Forex Auto-Trader

Demo-first MetaTrader 5 Expert Advisor prototype for Deriv Forex/CFD demo accounts.

## Status
Prototype v0.1. The source must be compiled in MetaEditor and tested on a Deriv demo account before use. No profitability is promised.

## Strategy
- EMA fast/slow crossover on completed candles
- RSI confirmation
- ATR-based stop-loss and reward/risk take-profit
- Equity-risk-based position sizing
- Daily equity drawdown lockout
- Maximum spread filter
- One open position per symbol and magic number
- No Martingale, grid, or loss-recovery sizing

## Install
1. In MT5 choose **File → Open Data Folder**.
2. Copy `mt5/Experts/DerivForexAutoTrader.mq5` into `MQL5/Experts/`.
3. Open MetaEditor and compile with **F7**.
4. Attach the EA to a Forex chart on a Deriv **demo** account.
5. Review every input before enabling Algo Trading.

## Initial test parameters
M15 timeframe, 20/50 EMA, RSI 14, risk 0.25%, daily loss limit 2%, reward/risk 1.5. These are test starting points, not optimized or proven settings.

## Safety
This version contains a hard check that refuses to initialize on non-demo accounts. It can still lose demo funds. Backtest across multiple market regimes and forward-test before considering any further deployment. Daily loss checks cannot protect against every gap, slippage event, terminal outage, or network failure.

The EA trades only the chart symbol. No credentials, passwords, or API tokens belong in this repository.
