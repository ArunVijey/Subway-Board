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
   written to `subway3.json.tmp` and renamed over the file, so the file is
   never half-written. Writes are chained so they land in order.
5. If the write fails, the toast says why ("Could not save · No space left
   on device") with RETRY, and the error log keeps the details.
6. The widget push: `WidgetBridge.snapshot()` builds a small JSON of about
   five weeks around today (events with repeats expanded, tasks, money per
   day, lines, the accent) and sends it over the `subwayboard/widget`
   channel. Kotlin stores it (`WidgetStore`) and redraws the widget.
   An unchanged snapshot isn't sent.

`flush()` writes now; it's called when the app goes to the background.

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

- `tool/check.sh`: format, analyze, the Dart tests through
  `tool/test_guarded.ps1` (never plain `flutter test` on the home PC), and
  the Kotlin unit tests. GitHub Actions runs the same on every push.
- `tool/quality/metrics.ps1`: size, long functions, catch sites, `dynamic`,
  casts, watchers, tests and coverage, compared with an earlier result.
- `tool/perf/`: frame and save timings from a profile build.
