# Trading homebase

- `index.html`: trade ticket and perps position sizing, journal, backtests, accounts and overlay script. Open it in a browser, or use the published artifact, which saves to your account.
- `overlay.pine`: TradingView indicator (Pine v6). Paste it into the Pine Editor.
- `engine.js`: backtest engine, used by the page and the scripts.
- `data.js`: generated. After changing `engine.js` or `overlay.pine`, run `node trading/scripts/backtest.mjs <folder of Binance 5m monthly zips>`.
- `watcher/`: desktop app that watches a chart on your screen and coaches you. See its README.
- `scripts/test-engine.mjs`: checks for look-ahead and hidden bias.

Backtests charge a cost per side but not funding. Nothing here places orders: you enter every trade yourself.
