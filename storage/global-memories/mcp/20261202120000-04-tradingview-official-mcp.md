---
date: 2026-12-02
keywords: ["mcp", "tradingview", "pine", "backtest"]
aliases: ["tv-mcp", "mcp.tradingview.com"]
trigger-on: ["tradingview-mcp", "pine-backtest"]
---

## TradingView ships an official remote MCP with Pine backtesting

`https://mcp.tradingview.com/mcp`, OAuth, public beta since September 2026, 38 tools in nine categories. Quotas are per plan: Essential 10 calls/day, Plus 20, Premium 50, Ultimate 500; the AI add-on raises any plan to 500/day and 50/minute.

The tools that matter for research: `run_pine_backtest` (real Strategy Tester report, with Deep Backtesting when `date_from` is given), `run_pine_indicator`, `validate_pine_script` (compile without saving), `get_alerts_log` (fire history **with webhook delivery status**), `get_ohlcv`, `get_economic_calendar` (macro events back to 2003).

Three traps. The terms forbid company or team use, forbid storing MCP-sourced data in a dataset, and forbid connecting MCP alerts to trading bots — so a research pipeline may use it interactively but must not depend on it. `create_alert` cannot set a webhook (TradingView requires 2FA, unavailable over MCP), so alerts with webhooks are still created by hand. And `get_ohlcv` intraday depth is only a few thousand bars — worse than a plain CSV export for 1H.
