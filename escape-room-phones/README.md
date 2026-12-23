# Escape room phones

Rings two phones in your escape room and connects them to each other. The game
master can listen from a third phone, muted, with no beep when they join.

Each player first hears that the game master can listen and presses 1 to agree.
Listening unlocks once both have agreed. Calls are not recorded.

## Setup

1. Get a [Twilio](https://www.twilio.com) account and a voice number. Calls are
   billed per minute per phone. Trial accounts can only call verified numbers.
2. Run `npm install`, then `cp .env.example .env` and fill it in.
3. Give the server a public HTTPS address so Twilio can reach it, using a host
   or a tunnel such as `ngrok http 3000`. Put that address in `PUBLIC_URL`.
4. Run `npm start` and open the control panel. Any username works; the password
   is `GM_PASSWORD`.

## Running a call

1. Choose two phones and press **Ring both phones**.
2. Each player answers and presses 1.
3. Press **Listen in**. Your phone (`GM_PHONE`) rings and joins muted.
4. Press **End call**, or either player hangs up, and it ends for everyone.

To change the wording, edit `NOTICE` in `app.js`. It can be in character, but it
must still tell players that someone can listen. Mention it in your booking
waiver too.

Call state is kept in memory, so restarting the server clears the panel. End any
active calls before you restart.
