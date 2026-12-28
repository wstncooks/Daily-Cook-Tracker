# Chart coach

A small always-on-top window that looks at one area of your screen after each 5-minute candle closes, reads the chart with Claude, and coaches you on the opening range plan. It works over any chart, Vest included, because it only looks at the screen. It never clicks, types or places orders.

Based on the idea of [SnapScalp](https://github.com/raghavan/SnapScalp) (MIT, see `LICENSE-SnapScalp`).

## Run it

1. Install Node.js 22 or newer from nodejs.org.
2. In this folder run `npm install`, then `npm start`.
3. Open Settings in the window and save a Claude API key from platform.claude.com. Or sign in: `ant auth login   # or set ANTHROPIC_API_KEY, ant CLI: https://platform.claude.com/docs/en/cli-sdks-libraries/cli/quickstart`
4. Click **Select chart**, drag around the chart, and click **Start watching**.

On a Mac, allow Electron under System Settings, Privacy & Security, Screen Recording, then restart the app.

Shortcuts: Ctrl/Cmd+Shift+L looks now, Ctrl/Cmd+Shift+A selects the area.

## Practice chart

Click **Practice chart** in the window. It needs no API key and costs nothing.

- **Practice** loads a random past weekday, hides what came next, and lets you step through it. Buy or sell when you think the plan would, then compare. It keeps score on this computer.
- **Live** shows the current Bitcoin or Ethereum price. The coach updates just after each 5-minute candle closes, beeps on a setup, and copies a ticket for the homebase.

Prices come from Coinbase, not Vest. Entries come from the backtested rule in `../engine.js`, through `plan.js`. Charts are drawn by [Vela](https://velacharts.dev) by LuxAlgo (Apache 2.0); its license needs the small logo to stay on the chart.

## Good to know

- Claude only reads the chart. `brain.js` decides in code whether it fits the plan, and anything unclear counts as no trade.
- Each look is billed to your API account, separately from a Claude subscription. The panel shows an estimate, and the daily limit starts at 40 looks.
- The selected area is sent to Anthropic, and the default model requires 30-day data retention. Leave balances and account numbers out of the box.
- If the default model declines a picture, the request falls back to another Claude model automatically.
- Keep `../engine.js` in place: the New York clock comes from there.

`npm test` checks the plan rules.
