# Subway Board

**Your day as a departure board.** Calendar, tasks and money in one Android app. Events are *departures* on
colour-coded *lines*, the one happening now glows with a live countdown, and one line of text adds a task, an event or
a spend.

Offline, no account, no ads, no tracking. Everything stays on your phone.

<p>
  <img src="subway_board/docs/screenshots/today.png" width="24%" alt="Today: the live departure glows yellow with a countdown, the next ones count down below it">
  <img src="subway_board/docs/screenshots/board-week-dark.png" width="24%" alt="Board week view in dark mode: each day's departures as coloured cards">
  <img src="subway_board/docs/screenshots/money-dark.png" width="24%" alt="Money tab in dark mode: net worth, spent this month, transactions to review and accounts">
  <img src="subway_board/docs/screenshots/widget.png" width="24%" alt="The home-screen widget with the day's departures and countdowns">
</p>

## What it does

**Board.** Your day (or week, or month) as departures with live countdowns. The current event glows, with a progress
bar along the bottom, and ended ones fold away. Up to 8 lines (A–H) with keywords, so new events land on the right
line by themselves. Reminders play boarding and departing chimes.

**Today.** The start screen: the day's departures, to-dos and the money you logged, in one list. Switch to **Week** for
the same across seven days.

**Quick add (+).** Pick Task, Event or Money at the top and type it the way you'd say it:

| You type | You get |
|---|---|
| `Gym tomorrow 6pm for 1h` | an event on the board |
| `Submit HW fri 5pm` | a task due Friday at 5 PM |
| `Lunch 180` | a ₹180 spend, in the category and account you used last time for "lunch" |
| `Pay rent ₹15000 1st monthly` | a monthly bill: ticking it off logs the payment |
| `Laptop service fri 3pm 3700` | a task, a 3 PM slot on the board *and* a ₹3,700 bill, all linked |

<img src="subway_board/docs/screenshots/quick-add.png" width="40%" alt="Quick add turning 'Laptop service fri 3pm 3700' into a task, a calendar slot and a ₹3,700 bill">

**Tasks.** Overdue, Today, Tomorrow, Upcoming and Someday, with stars, priorities, steps, reminders and custom repeats.
Swipe right for done, left for tomorrow. A task with an amount is a bill.

**Money.** What's left this month and per day, category budgets, accounts and credit cards, money lent and owed,
trip budgets, a net-worth graph, and a searchable log. Hide the amounts behind dots with one tap.

**Home-screen widget.** Day or week, with departures, tasks and money. Tick things off and add new ones right from the
home screen, even when the app is closed.

**End of the day.** Once the last departure has gone, the board flips letter by letter to **ALL DEPARTED**, like a
split-flap sign. Pages follow Android's back gesture under your finger, and a half-typed entry comes back as it was if
Android closes the app while you're away.

<p>
  <img src="subway_board/docs/screenshots/all-departed-dark.png" width="24%" alt="The board in dark mode after the last departure: ALL DEPARTED in split-flap tiles, see you tomorrow">
  <img src="subway_board/docs/screenshots/all-departed-light.png" width="24%" alt="The same end-of-day board in light mode">
  <img src="subway_board/docs/screenshots/back-gesture.png" width="24%" alt="Mid back-swipe: the Look and feel page slides away with the finger, Settings showing beneath">
  <img src="subway_board/docs/screenshots/settings-dark.png" width="24%" alt="Settings in dark mode: Calendar, Tasks and Money, then Look and feel, Notifications, Backup, Tips, Stability and updates">
</p>

**Yours to keep.** Light and dark themes with your own accent colour, an optional app lock, daily backups (to a folder you
pick, Google Drive included), import from `.ics` files, iCal links, CSV, or a Budget app backup, and export tasks, events and transactions to JSON
for any dates.

## Privacy

Everything you add stays on your phone, in the app's own private storage. There is no account, no server of ours, no
ads, no analytics and no crash reporting. The error log (in Settings, once something has gone wrong) stays on the
phone too, and leaves it only if you copy it.

**What leaves the phone, and only when you set it up or tap it:**

| What | Goes to | When |
|---|---|---|
| Calendar events, including a task's slot on the board | Google Calendar | Only if you connect a Google account (Settings → Calendar). Task lists and money never sync. |
| A request for each iCal link | The server behind that link | Only for links you add, when the app refreshes them. Nothing of yours is sent. |
| A request for the latest release | GitHub | Only when you tap **Check for updates**. |
| Your backup file | The folder you pick (Google Drive, for example) | Only if you turn on **Auto-backup daily** or save one yourself. |
| Your export file | Where you save it | Only when you tap **Export** (Settings → Backup & export). |

**On the phone:**
- The app keeps a copy from each of the last 7 days in its own storage, so you can restore after a mistake. Uninstalling
  the app deletes them.
- The backup file you choose is plain JSON. Anyone who can open that folder can read it, so pick a private one.
- With **App lock** on, the app asks for your screen lock, and the home-screen widget shows only times and lines: no
  titles, places or amounts (Settings → Money → Privacy).
- Reminders are local notifications. Their text shows on the lock screen the way your phone's notification settings
  allow.
- Android's own backup (Settings → Google → Backup on most phones) may include the app's data if you have it on, the
  same as for other apps.

## Install

1. On your Android phone, open the **[latest release](../../releases/latest)** and download `SubwayBoard-x.y.z.apk`.
2. Open it. If Android asks, allow your browser or Files app to **install unknown apps**.
3. Tap **Install**. Play Protect may warn because the app isn't from the Play Store; choose **Install anyway**.

Needs Android 7.0 or newer on a 64-bit phone. After that, update from inside the app: **Settings → Check for updates**
downloads the new version, checks its SHA-256 and installs it over the old one. Your data stays.

## Build from source

The app is Flutter (Dart) with Kotlin for the widget and the updater. It lives in [`subway_board/`](subway_board).

```sh
cd subway_board
flutter pub get
flutter build apk --debug --target-platform android-arm64
```

Needs Flutter 3.47 (stable) and the Android SDK. A debug build is signed with the debug key, so Android won't install it
over the released app (uninstall that first, which deletes its data). Release builds need the signing key in `android/key.properties` (never
committed) and stop without it.

- [Development guide](subway_board/docs/DEVELOPMENT.md): tests, the quality gate, the preview build, releases.
- [Architecture](subway_board/docs/ARCHITECTURE.md): how the data, the screens, the widget and sync fit together.
- [Google Calendar setup](subway_board/docs/GOOGLE_SETUP.md): the one-time Cloud setup for two-way sync.

## License

[MIT](LICENSE). Fonts: Barlow Condensed and Inter, both under the SIL Open Font License (in
[`subway_board/assets/fonts`](subway_board/assets/fonts)).
