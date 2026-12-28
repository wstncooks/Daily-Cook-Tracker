# Daily Cook Tracker

A shared planner for two people: tasks, goals, habits, a weekly check-in, and Whatnot live-stream sales tracking.

## Use it

- **Shared online version (recommended):** the published Claude artifact syncs live between both of you. Share it with your partner as an **Editor** from the Share menu.
- **Standalone version:** open `index.html` in any browser (or host it with GitHub Pages). Data is saved in that browser only. Use *Settings → Export backup* to move data between devices.

## Features

- **Today:** each person's focus and mood, today's and overdue tasks, habits, sales snapshot with goal pace, the week at a glance, and shoutouts to each other.
- **Schedule:** your Google Calendar next to your tasks. Week grid on a computer, day list on a phone. Add events by typing (`Dentist Tuesday 2pm`), or edit and delete them; changes save to Google. Shortcuts: arrow keys, `t` for today, `n` for a new event.
- **Tasks:** plan by day, week, month, quarter, year or someday. Filter by person. Repeating tasks (daily, weekdays, weekly, every 2 weeks, monthly).
  Quick-add understands `tomorrow`, `fri`, `12/24`, `this week`, `next month`, `!high`, `#business`, `@name`, `@both`, `every day`.
- **Goals:** counters, milestone checklists, and **Whatnot sales goals** that track automatically (gross, profit, items, streams or hours live) with an on-pace marker and "$ per day / per stream to hit it".
- **Sales:** gross, profit after fees, items, per-stream and per-hour stats, a sales chart, best weekday and time slot, and a full stream log.
- **Go Live:** a tap-to-log keypad during a stream. Timer, running total, $/hour and target progress. Your partner sees it update live. Ending the stream saves it to the log.
- **Whatnot CSV import:** works with the livestream report (one row per show) or an orders export (one row per item, grouped into streams). Columns are auto-detected and editable; already-imported shows are skipped.
- **Habits:** shared or individual, with weekly targets, streaks and a 16-week grid.
- **Calendar:** month view with tasks and daily sales.
- **Weekly check-in:** wins, struggles, gratitude and next week's top 3, next to that week's stats.

## Voice

Tap the mic next to quick-add, the calendar box or the Go Live amount, then speak. It stops by itself after a short pause.

- **Tasks and events:** your words fill the box for you to check before you tap Add. Try "Ship orders by Friday, high priority, for Sam" or "Dentist Tuesday 2 pm".
- **Go Live:** one tap logs one amount ("twenty five", "$12.50"), "giveaway" or "undo". Unclear phrases log nothing, and amounts over $200 wait for you to tap Add sale.
- **Where it works:** the published artifact uses the `dictation` capability, which needs a Chromium browser (Chrome, Edge) or the Claude desktop app, and must be declared on the artifact. The standalone page uses the browser's own speech recognition, which may send audio to the browser's maker. Where neither exists, the mic is hidden; your phone keyboard's own mic key still works in text boxes.

## Google Calendar

Works in the published Claude artifact only. It uses each viewer's own Google Calendar connector (Claude → Settings → Connectors), so there are no API keys. Events are read live and are never saved in the shared tracker data. The artifact must declare the `mcp` capability for `Google Calendar` with `list_calendars`, `list_events`, `create_event`, `update_event` and `delete_event`.

## Development

`src/app.html` is the source. Run `node scripts/build.mjs` to regenerate `index.html`.
