# Dayflow

A daily planner for iPhone (iOS 17+) and Mac (macOS 14+). It puts your calendar, your schedule and your to-do list on one timeline. SwiftUI, no server, no API keys, no third-party code.

## Open it

`Dayflow.xcodeproj` is ready to open. After changing `project.yml` or adding files, regenerate it with `brew install xcodegen && xcodegen`.

To look around with made-up data, choose Product → Scheme → Edit Scheme → Run → Arguments and add `-demo YES`.

## How it works

| Part | Where |
|---|---|
| Typed quick add, day layout, streaks (unit tested) | `App/Core` |
| Synced data: tasks, steps, wins, expenses, preferences | `App/Models` |
| EventKit calendars, reminders, and the `Planner` that joins them | `App/Services` |
| Screens | `App/Views`, `App/Design` |
| Home Screen and Lock Screen widgets | `Widgets` |

- **Calendars** come from EventKit, so Google Calendar works once the account is added in iOS or macOS Settings.
- **A scheduled task is a real event.** Its notes hold a `Dayflow task:` line that ties the two together on every device. Leave that line in place. Moving, renaming or deleting the event elsewhere updates the task.
- **iCloud** syncs tasks through SwiftData. Calendar events are never copied into iCloud by Dayflow.
- **Plan my day** suggests times for up to five open tasks around your events: due first, then by priority. Nothing reaches your calendar until you accept.
- **Points, levels, quests and badges** are all worked out from a list of finished tasks and focus sessions (`Win`), in `App/Core/Scoreboard.swift`. Change the numbers there.
- **Focus sessions** keep running while the app is closed, and end with a notification.
- **Notes** live on the task and are copied to its calendar event when you change them in Dayflow.
- **The look** is black, white and grey, set in `App/Design/Theme.swift`. Each calendar gets its own shade.
- **Money** keeps expenses, budgets and monthly bills in iCloud with everything else. `LogExpenseIntent` is the Shortcuts action behind Back Tap; `dayflow://expense` opens the same form in the app.
- **Widgets** read a small file the app saves to a shared App Group folder, covering the next seven days.

## Put it on your devices

You need a Mac with Xcode, and a paid Apple Developer Program membership. A free Apple ID can't use iCloud sync or TestFlight.

### 1. Set your team

1. Open `Dayflow.xcodeproj`. In Xcode → Settings → Accounts, add your Apple ID.
2. Click the blue **Dayflow** project, select the **Dayflow** target, then **Signing & Capabilities**. Keep *Automatically manage signing* on and choose your **Team**.
3. Do the same for the **DayflowWidgets** target.
4. If Xcode says the bundle identifier is taken, change `DAYFLOW_BUNDLE_ID` in `Config/Dayflow.xcconfig`. The iCloud container, App Group and widget names follow it. Don't edit the identifier in the Signing tab.
5. Under **iCloud** in the Dayflow target, check that the `iCloud.…` container is ticked and not red. If it is red, press the refresh button, or **+** to create it. Check the group under **App Groups** in both targets the same way.

Your Team ID is at developer.apple.com/account under Membership details. You can put it in `Config/Dayflow.xcconfig` too, so it survives regenerating the project.

### 2. Run it

1. **iPhone:** connect it by cable, tap Trust, and turn on Settings → Privacy & Security → Developer Mode. Choose the phone at the top of Xcode and press ⌘R.
2. **Mac:** choose *My Mac* and press ⌘R.
3. Sign in to the same iCloud account on both, with iCloud Drive on.
4. Add Google: on iPhone, Settings → Apps → Calendar → Calendar Accounts. On Mac, System Settings → Internet Accounts. Turn on Calendars.
5. In Dayflow, tap **Connect calendar** and allow full access.

### 3. Copy the iCloud schema to Production

TestFlight builds use iCloud's Production database, which starts empty. Skip this and sync works from Xcode but silently fails in TestFlight.

1. In Edit Scheme → Run → Arguments, add `-initCloudKitSchema YES`. Run once on a device signed in to iCloud, wait for `iCloud schema is ready` in the console, then remove the argument.
2. At icloud.developer.apple.com, open CloudKit Database, choose your container, then **Deploy Schema Changes**.
3. Repeat both steps whenever `App/Models` changes.

### 4. The subscription

Dayflow opens with one $4.00 monthly subscription, after a 7-day free trial for new subscribers. A purchase on iPhone also opens the Mac app. Running from Xcode uses the test store in `Config/Dayflow.storekit`, so nothing is charged.

1. In App Store Connect, open Business and accept the **Paid Apps** agreement, with your bank and tax details. Prices don't load without it.
2. Create the app first (step 5.1), then open it and choose **Subscriptions**. Create a group called Dayflow.
3. Add a subscription with the product ID `com.wstncooks.dayflow.monthly`, a length of 1 month and a price of $4.00. The ID must match exactly.
4. In the same subscription, add an **introductory offer**: type Free, 1 week, all countries, no end date. The app shows the trial only once this exists.
5. Fill in its display name, description and review screenshot (`Screenshots/iphone-paywall-dark.jpg` works).
6. For the App Store release, select the subscription on the version page so both are reviewed together. TestFlight doesn't need this, and testers are never charged.
7. Use `PRIVACY.md` as the privacy policy address. If this repository becomes private, put the page somewhere public and change `Links.privacy` in `App/Views/PaywallView.swift`.

### 5. TestFlight

1. At appstoreconnect.apple.com, choose Apps → **+** → New App. Tick iOS and macOS, and pick your bundle identifier. If the name Dayflow is taken, choose another; it only affects the store listing.
2. In Xcode, choose *Any iOS Device* at the top, then Product → **Archive**.
3. In the Organizer, choose **Distribute App** → App Store Connect.
4. When processing finishes, open the **TestFlight** tab, create an internal testing group and add yourself.
5. Install the TestFlight app on your iPhone, sign in and install Dayflow.
6. For the Mac, choose *Any Mac* and archive again.
7. Raise `CURRENT_PROJECT_VERSION` in `Config/Dayflow.xcconfig` before each new upload.

## The Mac download

Each GitHub Actions run makes `Dayflow-Mac.zip`, under Artifacts. It is fully open, because App Store payments only work in apps from the App Store or TestFlight. It isn't signed by a registered developer, so the first launch needs System Settings → Privacy & Security → **Open Anyway**, and iCloud sync and widgets are off: tasks, notes and expenses stay on that Mac. Calendars still sync through the Mac's own accounts. For a synced Mac app, use TestFlight.
