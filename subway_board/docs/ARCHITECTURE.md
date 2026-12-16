# Subway Board: how it fits together

A short map for finding your way around: where the data lives, how an edit
reaches the file and the home-screen widget, and how sync, backups and the
widget's own taps hook in. Written for 2.9.1.

## The layers

```
lib/
  core/      plain data and rules: the model, reading saved JSON, repeats,
             money maths, quick-add parsing, the accent, the error log.
             No widgets; nothing here knows about the screen.
  services/  the phone: platform channels (app, widget, backup), Google
             sign-in, notifications, updates.
  app/       the state the screens show: AppState and its parts.
  ui/        the screens. They read AppState and call its methods.
android/     Kotlin: the activity, the home-screen widget, the updater.
```

Imports only go down that list: `ui → app → services → core`. Nothing in
`core/`, `services/` or `app/` imports `ui/`.

## Where the data lives

- **One file**, `subway3.json`, in the app's private folder
  (`AppPlatform.docsDir()`). It holds everything: lines, events, tasks,
  money, settings. Its shape is `AppData.toJson()` in `core/model.dart`.
- **Reading it** is `normalize()` (`core/model.dart`), with
  `moneyFromJson()` for the money part. Each part has its own small reader;
  a value that's wrong is replaced by its default and, when the read runs
  under `readReported`, named in a `ReadReport` ("money.txns · amount: not a
  number (×2)"). Loading and restoring write one summary line to the error
  log when something had to be repaired.
- **Unreadable file**: it's kept as `subway3.json.corrupt-<time>` and the
  app starts empty instead of overwriting it.
- **Preferences** are part of the same file, under `settings` (and
  `settings.extra` for the newer ones), read through `CalendarPrefs`,
  `TaskPrefs` and `MoneyPrefs` (`app/prefs.dart`).

## AppState and its parts

`AppState` (`app/store.dart`) is the one `ChangeNotifier` the screens
watch. Its methods live in part files by area:

| part | what |
|---|---|
| `store.dart` | load, save, clock tick, toasts, tabs, the selected day |
| `store_events.dart` | events, the form, reminders, notification permission |
| `store_tasks.dart` | tasks, ticking (with repeats and bills), sort and filters |
| `store_money.dart` | transactions, categories, accounts, goals, budgets |
| `store_data.dart` | the welcome, .ics import/export, backups, restore |
| `store_widget.dart` | applying what was done on the widget |

Three parts are objects of their own, with their own listeners, so their
changes don't rebuild every screen:

- `app.lock` (`AppLock`): the lock screen and device authentication.
- `app.sync` (`CalendarSync`): iCal feeds and two-way Google Calendar, and "syncing…".
- `app.calendarPrefs`, `app.taskPrefs`, `app.moneyPrefs`: preferences
  (these still notify through AppState, since they change what screens show).

### How screens rebuild

No widget watches all of AppState. Each one selects what it shows:

- **`dataRev`** goes up on every `save()`. Every change to saved data goes
  through `save()` (a method that edits the data and doesn't save would
  leave the screens stale).
- **`clockRev`** goes up on each minute's tick.
- **`viewSig`** is what the main tabs select: `dataRev`, `clockRev` and the
  on-screen state (day, tab, views, filters, folds, money month). Toasts,
  the lock and sync status don't change it.
- Rows and small widgets select exactly their own values.

The accent colour is on `Pal` (the palette), which `SubwayApp` builds from
`AppState.accent`; a new accent reaches the screens through `PalScope`.

## An edit, from tap to file to widget

1. A screen calls an AppState method (`saveEvent`, `setTaskDone`, `saveTxn`…).
2. The method changes `s` (the `AppData`), then `commit()` or `save()`.
   `commit()` also offers UNDO in a toast.
3. `save()`:
   - bumps `dataRev`;
   - schedules the write (350 ms, so a burst of changes is one write);
   - schedules reminders (800 ms);
   - asks the widget bridge to push (600 ms);
   - checks whether today's backup is due.
4. The write: `encodeInBackground()` hands a copy of the data to a
   long-lived isolate that turns it into JSON, off the UI thread. It's
   written to a temporary file of its own (`subway3.json.<id>.tmp`) and renamed
   over the file, so the file is never half-written. Writes are chained so
   they land in order.
5. If the write fails, the toast says why ("Could not save · No space left
   on device") with RETRY, and the error log keeps the details.
6. The widget push: `WidgetBridge.snapshot()` builds a small JSON of about
   five weeks around today (events with repeats expanded, tasks, money per
   day, lines, the accent) and sends it over the `subwayboard/widget`
   channel. Kotlin stores it (`WidgetStore`) and redraws the widget.
   An unchanged snapshot isn't sent.

`flush()` writes now; it's called when the app goes to the background.

## Quick add: reading one line

`parseQuick` (core/quick.dart) runs `_QuickParser`'s steps in this order.
Each step removes its words from the text and adds a token (`QToken`), so the
sheet can show it as a chip and ✕ drops it (`ignore`):

1. **repeat** ("every month", "weekly");
2. **date** ("tomorrow", "fri", "1st", "25 dec");
3. **range** ("6-7pm", "9am–1pm", "from 6 to 8pm"): a start and a length from
   one set of words. It needs am/pm, a colon or "from", so "6-7" alone (a
   score, a count, "5-6 people") stays text. A length typed as well
   ("6-7pm for 2h") wins over the range's;
4. **time** ("at 6", "6pm");
5. **duration** ("for 2h", "45 min");
6. **tags** (#line, #category), then **priority and star** ("!1", "*"), then
   the **amount**; what is left is the title (where the line, account and
   category are guessed from).

## Suggestions: one tap, only when it fits

`SuggestChip` (ui/suggest_chip.dart) is the one look for "the app thinks you
mean this": "Log as spend · Food", "Make it a bill · Monthly", "Still going? ·
+30 min", the overdue chips ("Tomorrow", "This weekend"). The rules:

- It shows only when the case is clear, and changes nothing until it's tapped.
- One tap does the whole thing, through `snap()` → `commit()`, so the toast
  offers UNDO.
- The text is "Verb · detail"; the TalkBack label says what will happen.
- `dense` for list rows: 36 dp drawn, 48 dp to tap.

**Still going?** An event offers "+30 min" for 30 minutes after it ends, at
most twice (`offersStillGoing` in core/logic.dart; the count is in the
event's `extra`, so older builds keep it). On a repeating event only that
occurrence changes: it leaves the series (`exdates`) as a one-off.

**Moving a repeating task** ("Tomorrow", "This weekend", swipe left) keeps
the series' schedule: `Task.repBase` remembers the day it was due, and the
next one counts from there.

## The header wash

`HeadWash` (ui/page_head.dart) paints the accent fading from the top of the
screen: into the paper in light mode, into black in dark mode (gone before
the list starts). The dark peak is 30 %, capped per accent by
`darkWashPeak` so the grey header text keeps 4.5 : 1. Settings → "Colour in
dark mode" turns the dark one off (`Pal.darkWash`).

## Nothing hidden: gestures, hints and tips

Every swipe or hold has a visible twin and a TalkBack action (the full list
is in Settings → Tips, `settings_tips.dart` `kGestureTips`): task rows offer
**Mark done** / **Move to tomorrow** as custom actions, the Ends chip has a
**Quick lengths** link (`FormRow.onHint`), the net worth chart reads a day
on a tap and steps with TalkBack's swipe up / down, and category tiles
expose their hold.

First-use hints (`first_hint.dart`) are one line where a swipe applies.
Tabs stay alive in a stack, so a hint can't count as seen just by being
built: it goes when the swipe is used (`seeHint` in the swipe handlers) or
closed, and is kept in settings `extra['hints']`. Tips → "Show the hints
again" clears it. The quick-add examples on the Tips page are data
(`kQuickTips`) and `settings_hub_test.dart` parses each one, so the page
can't promise what the parser doesn't do. The same test keeps the Settings
hub to one 412 × 915 screen.

## The home-screen widget

- It draws from the last snapshot (`android/.../widget/WidgetData.kt`).
- Its taps (ticks, quick adds) go into a queue in the widget's
  SharedPreferences (`WidgetActions`, rules in `ActionQueue`). Until applied,
  the widget draws pending ticks as done.
- Whoever has the data applies the queue: the open app (`drainWidget()`),
  or, when the app isn't open, a short-lived background engine running
  `widgetWorker()` in `main.dart`. Applying is idempotent, then the actions
  are acknowledged and removed.
- The widget's + opens `quickAddMain()`: just the quick-add sheet, reading
  the data but never writing it. What it adds goes into the same queue.
- Its header wash matches the app's: the snapshot carries the accent and
  `darkWash`, dark mode's peak as the app works it out (`darkWashPeak`,
  capped per accent; 0 with "Colour in dark mode" off), and
  `Ink.headWash` draws either mode's fall-off. Android 11 and older get a
  plain header (they can't round the widget's content).
- Light or dark comes from the phone's own setting (`Pal.isNight`), not
  the process's configuration, which goes stale because the app handles
  theme changes itself. While the process runs, a theme switch redraws the
  widgets (`watchTheme`); the app's snapshot doesn't change, so nothing
  else would.

## Sync

`CalendarSync` (`app/calendar_sync.dart`):

- **iCal**: each feed is fetched, read (`parseIcs`, repeats expanded within
  30 days back to a year ahead) and merged (`merge` in `core/logic.dart`) by
  key; events of removed feeds go.
- **Google (two-way)**: local edits marked `dirty` and pending deletes are
  sent first, then each enabled calendar is pulled and merged.
- Runs at launch, every 10 minutes while open, on resume (if it's been more
  than 2 minutes), and 6 s after an edit to a Google event.
- A failure is written to the settings' `lastSyncError` (the sync line in
  Calendar settings and the top bar). Offline, nothing is dropped and
  unsent edits wait for the next sync.

## Backups

- **Phone copies**: one a day, the last 7, in the app's folder; plus the
  last 3 copies made just before a restore.
- **Auto-backup file**: a file the user picks (for example in Google Drive),
  overwritten daily. A daily run that would replace a backup with one that
  lost most of its transactions is skipped and reported.
- **Restore** replaces the data (keeping this phone's App lock setting) after
  saving a copy of what was there.

## Errors

`errorLog` (`core/error_log.dart`) keeps the last 50 things that went wrong,
in memory only; Settings → About → Error log shows them. Errors already
shown to the user (a `UserFacingError`, like "could not connect") aren't
logged again. The app, the widget worker and quick add each keep their own.

## Checks

- `tool/check.sh`: format, analyze, the size gate (no function over 80
  lines, no file over 1,000), the Dart tests through
  `tool/test_guarded.ps1` (never plain `flutter test` on the home PC), and
  the Kotlin unit tests. GitHub Actions runs the same on every push, and
  builds a debug APK to download.
- `test/goldens_test.dart`: pictures of the chips, rows and quick add, light
  and dark, on Windows only (see DEVELOPMENT.md).
- `test/a11y_guidelines_test.dart` and `tool/a11y/audit.py`: tap targets and
  names for TalkBack and Switch Access (`docs/A11Y-CHECKLIST.md`).
- `tool/quality/metrics.ps1`: size, long functions, catch sites, `dynamic`,
  casts, watchers, tests and coverage, compared with an earlier result.
- `tool/perf/`: frame and save timings from a profile build.

## Stability & usage (2.13)

`core/health.dart` is the data and `services/health_store.dart` keeps it in
`health.json` next to the data file. Only the app loads it, after the first
frame; the widget's quick add and worker never do, so nothing there counts.

- **Crashes and freezes** come from Android's exit reasons
  (`ApplicationExitInfo`, API 30+, `AppExits.kt`), read at each start. Only
  `REASON_CRASH`, `REASON_CRASH_NATIVE` and `REASON_ANR` are kept, and
  `lastExit` makes sure each is counted once. Uncaught Dart errors come from
  `logUncaughtErrors` in `main.dart`. Entries are kept 90 days, 200 at most.
- **Usage counts** are off until switched on in Settings → Stability. A
  `SuggestChip` with `count:` counts shown (once per chip, `countFor` subject
  and day) and tapped. Quick add counts saves, and of those, how many had a
  chip dropped (✕) or something picked by hand.
- Writes go one at a time (`_chain`); counts are written 3 s after they
  change and when the app is hidden.
- Nothing here is ever sent anywhere.

## Back gesture, kept drafts and the end of the day (2.14)

- **Predictive back.** Android 14+ shows the screen beneath while you swipe
  back (`android:enableOnBackInvokedCallback`). The app's own page routes
  (Settings and its pages, Search, Lines, Money pages) have custom
  transitions, which Flutter's gesture doesn't drive by itself: `BackScrub`
  (`ui/motion.dart`) listens for the gesture and runs the route's transition
  backwards under the finger. While it's held, `pageCurve` drops the
  transition's curve so the page moves one to one with the finger. A back
  button press (no swipe) just goes back.
- **Kept drafts.** Android can close the app while it's in the background,
  and the Flutter engine goes with it. Each form (event form, task sheet,
  money entry, quick add) mixes in `KeepsDraft` (`services/resume.dart`):
  when the app is hidden it writes what's typed to `resume.json`; closing the
  form deletes it. On the next launch the shell reopens that form with the
  draft (`reopenLeftForm`), once, if it's under a day old and the item it
  was editing still exists. A brought-back quick add opens with the keyboard
  down.
- **Keyboard insets.** `MainActivity.onWindowFocusChanged` asks for the
  window insets again when the app comes back: Android hides the keyboard
  while the app is away, and Flutter would otherwise keep its height (the
  tab bar stayed hidden behind an empty band).
- **ALL DEPARTED** (`ui/all_departed.dart`). When today had departures and
  all of them are over, the board's empty state flips letter by letter like
  a split-flap sign, once a day (a second visit shows it settled), and not
  at all with reduced motion. TalkBack reads it as one line.
