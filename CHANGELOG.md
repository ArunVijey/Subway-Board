# Changelog

Every release of Subway Board, newest first. Each one is on the
[releases page](https://github.com/ArunVijey/Subway-Board/releases) with its APK and SHA-256.

## 2.16.0 (2026-12-16)

Announcements before your events, a daily summary, hours per line, a spending forecast and quick add templates.

### New

- **Platform announcements:** a notification before each event starts ("GYM · departs in 10 min"). Off until you turn it on in **Settings → Calendar → Alerts**, where you pick how early and which lines.
- **Daily summary:** a morning timetable of your departures, to-dos and bills, and an evening "End of line" with the day's spending and what's left. Each is off until you turn it on, in **Calendar → Alerts** and **Money → Alerts**.
- **Line stats:** open **Lines → Line stats** for the hours on each line this week, this month, last month or over 3 months, and how that compares with before.
- **Spending forecast:** under Spending pace, "At this pace you'll finish ... over" or "under", from the fourth day of your budget month. Tap it to see the working.
- **Low-balance bills:** a bill due soon that its account can't cover is marked. There's an optional notification too, in **Money → Alerts**.
- **Looks recurring:** Money spots spends that repeat, like a subscription, and offers to make them bills. **Not a bill** dismisses one.
- **Quick add templates:** save a day ("Gym day") or type one out, then add all of it to any date at once. One UNDO takes it back.

### Fixed

- Quick add's button was cut off above the keyboard. It now stays in view.
- One failed save could stop every later save until the app was restarted.
- Something done on the home-screen widget is kept there until the app has actually saved it.

## 2.15.1 (2026-12-16)

The home-screen widget follows your accent strength.

### Fixed

- **Accent strength on the widget:** **Settings → Look & feel → Accent strength → Backgrounds** now also sets how much of your accent colour fades into the top of the home-screen widget, in light and dark mode. Android 12 and newer. The other two sliders have no matching part on the widget.

## 2.15.0 (2026-12-16)

More of your accent colour, and you choose how much.

### New

- **Accent on every page:** backgrounds, cards, fields, buttons, switches and the bottom bar take on your accent colour, in light and dark mode. With **Colour in dark mode** off, the background and the bottom bars stay pure black.
- **Accent strength:** three sliders in **Settings → Look & feel** set how much of the colour you get, from weak to strong: Backgrounds, Cards & surfaces, and Buttons & highlights. **Reset to default** puts them back.

### Fixed

- The time picker's AM/PM switch follows the theme instead of showing teal.

## 2.14.2 (2026-12-04)

The end of the day reaches the home-screen widget.

### New

- **ALL DEPARTED on the widget:** once today's last departure has gone, the widget's day view shows the same split-flap ALL DEPARTED board as the app, in your accent colour, with "See you tomorrow" and how many departures the day had, instead of "No more departures today". The board stays put rather than flipping, because a widget can't play the animation. TalkBack reads it as one line. The ended departures are still one tap away under **1 ENDED ▾**.

## 2.14.1 (2026-12-04)

The home-screen widget gets dark mode's colour, and follows light and dark again.

### Fixed

- **The widget in dark mode:** its header now has the app's dark look, your accent colour fading into black, instead of the plain black bar. It follows your accent, and **Settings → Look & feel → Colour in dark mode** (off: pure black, as before). Android 12 and newer; older phones keep the plain header, as in light mode.
- **Switching light and dark:** when the phone changed between light and dark while the app was running in the background, the widget could stay in the old theme until the app was closed. It now switches with the phone.

## 2.14.0 (2026-12-04)

The back gesture you can feel, nothing lost when Android closes the app, an end-of-day board, and a full accessibility pass.

### New

- **Predictive back:** on Android 14 and later, swiping back from the edge slides Settings, its pages, Search, Lines and the Money pages away under your finger, with the screen beneath showing through. Let go early and the page stays.
- **Nothing lost when Android closes the app:** if Android shuts the app while it's in the background, the event, task, money entry or quick add you were typing comes back as it was the next time you open it (within a day). Closing the form yourself forgets it.
- **ALL DEPARTED:** once today's last departure has gone, the board flips letter by letter to ALL DEPARTED, like a split-flap sign, with "See you tomorrow" and the day's count under it. Once a day; with reduced motion it's simply there.

### Fixed

- After typing with the keyboard up, leaving the app and coming back could leave the tab bar and + hidden behind an empty band at the bottom of the screen until the app was closed. Fixed.

### Accessibility

- Every control is at least 48 × 48 dp: the quick-add line, every text field in the sheets, the Refund chip's tap area and the net-worth fold arrow were smaller.
- Switches in the money, task and event forms are read with their row ("Leave out of budgets, switch, off") and flip with a double tap anywhere on it; the Money sections' switches say the section's name.

### Under the hood

- Tests for whole stories (typing a bill, paying it, undoing), the Money actions behind Settings, accessibility guidelines on every main sheet, and screenshot tests of the chips, rows and quick add in light and dark.
- `CHANGELOG.md` with every release; CI also runs the size gate and builds an APK to download.
- `tool/a11y/audit.py` and `docs/A11Y-CHECKLIST.md` for TalkBack and Switch Access.

## 2.13.0 (2026-12-04)

See how the app is holding up: crashes, freezes and (if you want) which suggestions you actually use. All of it stays on your phone.

### New

- **Stability:** Settings → **Stability** shows crashes, "not responding" freezes and errors from the last 30 days, the most recent ones with their time, and the error log. Android reports a crash the next time the app opens (Android 11 and later). Kept on your phone for 90 days, never sent anywhere.
- **Usage counts (off until you turn them on):** on the same page, **Count usage** counts how often each suggestion chip (Log as spend, Make it a bill, Still going?, Tomorrow, a later day) is shown and tapped, and how many quick-add saves had a part dropped or changed by hand. A chip that is often shown and rarely tapped is one that guesses wrong. **Start again from zero** clears them.

### Changed

- Settings: the General group now ends with **Stability** and **Check for updates**, and Notifications shows a line under it only when alerts are paused.

### Under the hood

- `tool/perf/measure.py` measures start-up, memory and battery over adb without touching the app's data. Emulator results are in `tool/perf/RESULTS-2.13.md`: no wake locks held, no background jobs, and the widget's tick never wakes the phone.

## 2.12.0 (2026-12-03)

Export your data for any dates, and a widget that keeps your secrets when App lock is on.

### New

- **Export to JSON:** Settings → **Backup & export** → **Export to JSON**. Pick any of tasks, calendar events and transactions, then the dates: this month, last month, the last 3 months, this year, all time, or your own From and To. The button shows how many items go out. The file is easy to read: dates written out, amounts in rupees (240.5, not 24050), and lines, categories and accounts by name.
- **A private widget:** with **App lock** on, the home-screen widget shows times and lines only. Events read as their line ("Social · 11:25 PM"), tasks as "Task", money as "Spent", and every amount as •••. Want it all back on the widget? Settings → Money → Privacy → **Hide details on the widget**.

### Changed

- "Backup & restore" is now **Backup & export**.

### Under the hood

- A frozen backup file from today is now restored in every test run, with its totals checked, so a future change can't quietly break restoring older backups.
- The README has a **Privacy** section: what stays on your phone, what leaves it, and when.

## 2.11.0 (2026-12-03)

Nothing hidden: every swipe now has a button, and Settings fits on one screen.

### New

- **Tips & gestures:** a new page in Settings lists every swipe and hold, and nine things you can type into quick add ("gym tomorrow 6-7pm", "rent 15000 1st monthly", "+5000 salary"). It also has **Add widget to home screen** and **Show the hints again**.
- **First-use hints:** one quiet line under your to-dos, on the Board and on Money tells you what a swipe does. It goes away once you use that swipe or close it.
- **Quick lengths:** under an event's end time there's now a **Quick lengths** link. Holding the end time still works too.
- **Net worth chart:** tap a day to read it; tap it again to let go. Dragging still works.
- **TalkBack:** task rows offer **Mark done** and **Move to tomorrow** (the two swipes), the net worth chart steps day by day, and you can hold a category to edit it.

### Changed

- **Settings fits on one screen.** Appearance, accent colour, colour in dark mode and vibration are now under **Look & feel**. Add widget to home screen moved to Tips. The version shows on **Check for updates**, and the error log only appears once something has gone wrong.

### Fixed

- A long end time ("12:45 AM tomorrow · 1 hr 20 min") no longer gets cut off in the event editor.

## 2.10.1 (2026-12-03)

Dark mode gets your accent colour, and moved bills keep their date.

### New

- **Colour in dark mode:** your accent now fades into the top of the screen in dark mode, the way it fades into the paper in light mode. It's gone before the list starts, so the rest stays pure black. Bright accents like yellow and lime are toned down so the header text stays easy to read. Prefer plain black? **Settings → Colour in dark mode**.

### Fixed

- **Moved bills keep their date:** moving an overdue repeating task (Tomorrow, This weekend or a swipe left) used to change its schedule for good. Rent due on the 1st and paid on the 26th was then due on the 26th every month. Now it's back on the 1st. Weekly tasks go back to their weekday too. Changing the date in the task editor still sets a new schedule.
- **Quick add:** "gym 6-7pm for 2h" is now 6 PM for 2 hours, without "for 2h" left in the title.
- **Overdue chips:** the second chip never picks the same day as "Tomorrow". It's "This weekend" Monday to Thursday, "Sunday" on Fridays, "Next week" on Saturdays and "Next weekend" on Sundays.
- The "Hold for quick lengths" hint under an event's end time stays on one line.
- The Board does less work each minute.

## 2.10.0 (2026-12-03)

One-tap suggestions: set an event's end time, type time ranges, turn a spend into a bill, stretch an event that ran over, and move a late task.

### New

- **Ends row:** the event form now asks when an event ends, not how long it lasts ("9:00 PM · 3 hr"). An end after midnight reads "1:00 AM tomorrow". Hold the row to pick from quick lengths instead.
- **Longer events in quick add:** Length now goes up to 5, 6 and 8 hr, plus **Custom…**, which asks for an end time.
- **Time ranges:** type "gym 6-7pm", "class 9–11am", or "dinner from 6 to 8" and quick add sets both the time and the length, as an event or a task. Bare numbers like "6-7" or "250-300" are left alone.
- **Make it a bill · Monthly:** in MONEY, a line like "rent 15000 1st monthly" offers a chip that turns it into a repeating bill in Tasks, keeping the amount, category and account. Ignore it and the spend logs as before.
- **Still going? · +30 min:** for 30 minutes after an event ends, a chip on Today and the Board pushes its end back 30 minutes, up to twice. On a repeating event it changes today only. UNDO puts it back.
- **Overdue tasks:** two chips under a late task, **Tomorrow** and **This weekend**, move it in one tap. Its time of day stays, and its board slot moves with it.

### Changed

- The quick-add calendar chip shows the span ("Calendar · 6:00–7:30 PM").
- A repeating task line no longer offers "Log as spend".

Every chip works with TalkBack. Older versions can still read data saved by this one.

## 2.9.5 (2026-12-03)

Fixes from an independent audit: the week view's money is drawn right, totals are labelled, and the app looks after your data better if something goes wrong.

### Fixed

- **Week view money:** transfers, goal saves and repayments looked like spends there. They now look the same as on the Money tab ("SBI Savings → HDFC Credit", "Into Laptop", "+₹2,000 Paid back"), and TalkBack says whether money came in or went out.
- **Unreadable data:** if the app ever can't read its data file, it now says so and offers **Restore a backup** or **Start fresh**. It no longer opens empty and saves over the file.
- **Faster edits:** ticking a task or logging a spend no longer copies all your data as text first, so taps should feel smoother (measured 30× less work per edit on a PC).
- **App lock:** while it's on, the app's preview in recent apps stays hidden.
- **Updates:** a download that stalls now stops after 30 seconds instead of hanging.
- **Budget alerts** wait for the UNDO toast to finish instead of cutting it short.
- Finished events are easier to read (3:1 contrast or better in light and dark).

### Changed

- **Week day totals** say what they are: "₹4,149 SPENT", like the Day view.
- **Spending pace:** the key matches the line's colour, and it now reads "OVER PACE" instead of "AHEAD OF PACE".
- **Quick add:** if you type a past spend (like "lunch 250") as a task, a **Log as spend · Food** chip offers to log it as money. The sheet also keeps one height as you type and switch modes.
- **Today** lists the day's money oldest first, like its events. Due times read the same everywhere ("Yesterday · 5:00 PM"), and entries to review say so.
- **Money:** the second net-worth section is now **TREND**, with no repeated accounts link.

## 2.9.4 (2026-12-03)

**Light-mode widget and TalkBack fixes.**

### Widget

- In light mode the widget now has the app's look: the warm light background and the soft accent-colour wash at the top, instead of the old black header bar. It follows your accent colour. (The wash needs Android 12 or newer; older phones get the plain light background.)

### TalkBack

- Settings switches (Vibration, Notifications and the rest) are read once, not twice.
- The accent colour swatches say their names (Subway yellow, Amber, Coral…).
- Day headings, the live card, money calendar days and the Refund chip are each one clear announcement, and still open or toggle when double-tapped.

## 2.9.3 (2026-12-03)

Polish from an outside audit: clearer Money labels, a tidier week, and quick add that the keyboard can't cover.

### Changed

- **Week view:** a day with nothing on it is one quiet line ("NO DEPARTURES"), not a heading plus an empty box, so today comes up sooner. In both the Board and Today weeks.
- **Quick add:** "log and add another" is now a **＋** beside the LOG button, with a count of how many you've logged, so the keyboard never hides it.
- **Money:** the net-worth chart says **LAST 30 DAYS** (90 days, 6 months, 12 months), so it no longer reads like the **THIS MONTH** figure above it. Axis amounts read ₹50k, like everywhere else.
- **Tabs:** going back to a tab just fades it in. Rows flip in on the first visit and when the day, view or data changes, not on every switch.
- **Other** and any category without an emoji show a 🏷️ tag instead of a grey dot (in the app and on the widget).

### Fixed

- **TalkBack** read every task's title twice. It now reads it once.
- The countdown's departure-board seam could show as a stripe over the live row's glow. It's now cut out of the digits, so the row shows through.

## 2.9.2 (2026-12-03)

A small fix: switching tabs is smooth again.

### Fixed

- **No more flicker when switching tabs.** Going back to a tab faded it in, then blanked its rows and slid them in a second time; the tab being left blanked its rows at once. Now the rows slide in once, with the fade, and the tab you leave simply fades out. (Since 2.8.0.)
- **Check for updates** looks in the renamed repository, ArunVijey/Subway-Board.

## 2.9.1 (2026-12-01)

A quality release: the same app, built to last. Under the hood it's tidier, better tested and easier to trust; on screen almost nothing changes.

### What you'll notice

- **Error log.** Settings → About → Error log lists what went wrong since the app opened (the last 50), with Copy all for a bug report. It stays on the phone and empties when the app closes.
- **"Could not save" says why** ("Could not save · No space left on device") and offers **RETRY**.
- **Smoother updates of the screen.** Toasts, the lock and "syncing…" no longer redraw every screen and row.

### Under the hood

- **Every error is accounted for.** Each place that catches an error either says why it's expected or records it in the error log.
- **Saved data is read carefully.** A value that's wrong is repaired as before, and now the log names the field ("money.txns · amount: not a number").
- **Clearer structure.** App lock, calendar sync and preferences are their own parts; no function is longer than 80 lines.
- **More tests.** 297 app tests (was 244) and the first 14 for the home-screen widget and the updater's checksum; 75% of the code is tested (was 63%). Save → load → save gives back exactly the same file.
- **Release builds** refuse to be signed with anything but the release key.
- Speed checked against 2.9.0 with the same data and the same scrolls: no slowdown.

## 2.9.0 (2026-12-01)

A typography release: every piece of text now uses one type scale, amounts get a ₹ that matches their numbers, and the app is easier to read and to use with TalkBack.

### What's new

- **One type scale.** The app used 101 slightly different text styles; it now uses 13, so titles, labels, amounts and times line up across every tab, sheet and the home-screen widget.
- **₹ that matches.** Barlow Condensed has no rupee sign, so every amount borrowed a wide one from Android. The bundled fonts now carry a ₹ drawn to sit with the numbers.
- **Bigger where it counts.** Countdowns and net worth are larger; section heads, buttons and labels are a readable 15.
- **Date and time pickers** use the board's type instead of Material's.
- **Transactions show the time first** ("10:00 AM · Food · HDFC Credit"), so a long category or account name is what gets shortened, never the time.

### Easier to read

- Every text colour is checked against WCAG AA on every background in both themes. Fixed: faint section counts, the "NO DEPARTURES" / "NOTHING PLANNED" boxes, and the time and line badge on blue and violet agenda cards.
- With TalkBack, section heads, sheet titles and page titles are headings (swipe between them), read as words: "To do, 3", not spelled out.

### Smaller

- Fonts trimmed to what the app draws: the APK is 170 KB smaller. No visible change.
- Speed checked against 2.8.0 with the same data and the same scrolls: no slowdown.

## 2.8.0 (2026-12-01)

A speed release: saving, launching, quick add and switching tabs are all faster, measured on a real phone with a real history. Plus Check for updates in Settings.

### What's new

- **Check for updates** (Settings, under the version): finds the newest release, shows what's in it, downloads it with progress, checks the file against its SHA-256, and hands it to Android's installer. Nothing runs unless you tap it.
- **Version link**: tap the version in Settings to open the releases on GitHub.

### Faster (measured on a Nothing Phone (2a), 120 Hz, 1,960 transactions)

| | 2.7.1 | 2.8.0 |
|---|---|---|
| Screen-thread time per save | 17–23 ms | 1.3–3.9 ms |
| Cold start (median of 10) | 505 ms | 373 ms |
| Worst frame opening quick add | 56 ms | 15.7 ms |
| Tab switching (dropped-frame time) | 7.0 ms/s | 3.8 ms/s |

- Saving happens off the screen's thread, so edits no longer drop frames.
- Launch no longer waits on Android while it's busy starting up.
- Quick add no longer rebuilds itself on every frame while the keyboard slides up.
- Tabs you've visited stay ready; a hidden tab pauses and catches up when you come back.
- The net-worth chart lays its labels out once instead of on every frame.

### Fixes

- Messages ("You have the latest version", backup and widget hints) showed underneath Settings and other pages; they now show on top.

## 2.7.1 (2026-12-01)

The 2.7 release: a new Week view setting, plus a full code-quality pass behind the scenes. 2.7.0 was tagged but never released; this build has all of it, with the last of the clean-up finished.

### What's new

- **Week view** (Settings → Calendar → Week view): *Calendar week* or *Next 7 days*. With Next 7 days the week starts on the day you're looking at ("NEXT 7 DAYS DEC 1 – 7"), and the arrows move 7 days at a time. Today, the Board and the home-screen widget all follow it; the month grid and Daily Moons stay calendar-based.
- The repeat picker's weekdays follow your week start.

### Under the hood

- Stricter analysis and formatting, with every finding fixed; errors are typed instead of swallowed.
- No source file over 1,000 lines, and no function over 150 lines (the demo data and the SVG path reader aside). Long screens are built from small named pieces.
- Duplicated code merged (form rows and chips in the Money sheets, calendar settings captions, the agenda list shared by week and month views).
- Unexplained numbers given names (animation timings, faded opacity, text line height, save and reminder delays).
- The rewritten quick-add parser and Budget-app importer were checked against the old code: identical results on 7,560 sample phrases and on a real Budget backup.
- Nothing changes in how the app behaves, and the live row's glow is untouched.

## 2.6.0 (2026-11-30)

A settings release: Settings is now a hub with its own page for Calendar, Tasks and Money, with new choices on each, plus a round of fixes from a full audit.

### What's new

- **Settings hub**: Calendar, Tasks and Money cards with a live summary each; tap one to open its page. General settings (appearance, accent, vibration, notifications, widget, backup, about) sit below
- **Calendar**: week starts on Sunday or Monday, 12- or 24-hour time, default event length and default line
- **Tasks**: default reminder time, auto-clear completed tasks after N days, show or hide completed tasks on Today
- **Money**: default account for new spends, budget month starting on any day 1–28 (the header shows the cycle, e.g. "25 Nov – 24 Dec"), hide net worth by default, and App lock (fingerprint or screen lock to open Money)
- **Motion**: cards open into their pages, summaries roll when they change; with animations off everything simply fades
- **Backup**: the phone's own daily copies can now be restored from Settings → Backup → Restore from a phone copy, and every restore first keeps a copy of what was there
- Light mode's header gets a soft accent wash

### Fixes

- Budget rollover no longer counts months before your history (a ₹1,500 budget could show as ₹15,225)
- Quick add: "Run 5k" is a distance, not a ₹5,000 bill; "marathon", "novels" or "decorate" are no longer read as months; "31st" skips months without one; a spend typed a day or two ahead stays this year
- Monthly tasks on the 29th–31st keep their day after February
- Un-ticking a repeating task's done copy no longer creates a duplicate
- Changing a category limit no longer rewrites past months
- Fortnightly, quarterly and custom repeats move their board event along when ticked
- Quick add keeps what you typed if you close it without adding
- Account balances hide along with net worth; custom budget months say THIS CYCLE
- Board and Today use the same words ("1 ENDED"), and the finished list folds away at midnight
- The Money header labels its figure (SPENT), long date chips stay on screen, setting values no longer cut off at large text

## 2.5.0 (2026-11-30)

A big polish release: Today leads with your day, headers shrink as you scroll, a properly light light mode, and many rough edges smoothed out.

### What's new

- **Today leads with your day**: departures first, then to-dos, then the day's money; net worth appears once, folded into a slim line if you like
- **Headers shrink as you scroll** on Today, Board, Tasks and Money, and settle fully open or closed
- **Light mode is fully light**, and every colour pairing meets WCAG AA contrast in both themes
- **One look everywhere**: the same switches, page headers and date style on every tab
- **Bigger text works**: nothing clips or overlaps at large font sizes, and every button has a full-size touch area
- **Net worth adds up**: one calculation everywhere, and assets − debts now equals net worth (loans and goals included); the chart's scale sits on round values
- **Quick add**
  - Each value shows in one place, and a ✕ on any active control drops it; retype and it's read again
  - Events: one-tap times (9 AM – 8 PM or Other…), Length and Repeat
  - Name an account in the line: `Lunch 180 cash`, `SBI to cash 2000`
  - Transfers show each account's balance before and after
  - A note appears when switching mode changes what "fri" means
- **Settings** regrouped (Display, Board, Tasks, Money, Notifications, Sync & backup, Import & export, About), with plain-language messages

### Fixes

- Live countdowns read "1:00 HRS LEFT" (not MIN LEFT), in the app and the widget
- Calendar sync now actually runs every 10 minutes while the app is open
- Sheets never slide under the status bar when the keyboard is up
- The Board's ALL-DAY pill no longer covers line F
- Budget alerts show as off while notifications are off
- TalkBack reads each row and header once, and countdowns as whole numbers
- Smoother: money totals are cached, and fewer screens redraw on the minute tick

## 2.4.1 (2026-11-30)

Income and transfers straight from the +, every day's net in the Money list, and a quick-add sheet that stays still.

### What's new

- **Day net in the Money list**: each day shows what it came to, `+₹56` in green when more came in than went out, `−₹86` when it didn't. Transfers and loans don't count toward it
- **Spend · Income · Transfer in quick add**: the third tab is now **MONEY**, with a switch to log income or move money between two accounts in one go, with no editing afterwards
- **Income is spotted for you**: salary, refund, cashback and received, plus any title you've logged as income before
- **One height for Task, Event and Money**: switching tabs no longer makes the sheet jump
- **Even tool grid**: task and event tools sit three to a row and fill the sheet
- **Event quick add**: one-tap start times (9 AM to 8 PM), plus **Length** and **Repeat**

### Fixes

- Long hints and date shortcuts no longer wrap onto a second line on narrow screens or with large text

## 2.4.0 (2026-11-25)

Adding things got a lot smarter, tasks got the features they were missing, and the yellow is now your colour.

### What's new

- **Spends learn from you**: `Lunch 180` goes to the category and account you always use for lunch, not a guess from a keyword list. The reason shows under it ("what you picked for "lunch" · 72 times")
- **Category and account always on screen** in quick add: a strip of categories (plus a searchable grid with recent ones and "+ New") and account chips. Your pick always sticks
- **Past titles suggested as you type**, and **Log and add another** for a stack of receipts
- **Priority** P1–P3 (`!1` or `p1` in quick add), with a sort-by-priority toggle on Tasks
- **Reminders per task**: at the time, before it, or days ahead at 9:00
- **Custom repeats**: every N days / weeks / months / years, on chosen weekdays, counted from the due date or from when it's done, ending on a date or after N times (`Water plants every 3 days`)
- **Task quick add**: date shortcuts, Remind, Repeat, Priority, Steps, Note and More (opens the full editor with everything filled in)
- **Redesigned task editor**; bills get a real category and a pay-from account
- **Accent colour**: Settings → Display → Accent colour. A colour wheel and swatches replace the yellow everywhere, the home-screen widget included, always bright enough to read

### Fixes

- Tapping the category chip in quick add no longer drops the category to "Other"
- **More** in quick add works while the keyboard is up
- Bills paid from a task now use the account you choose

## 2.3.3 (2026-11-23)

First release of the native Subway Board app: a calendar that looks like a subway departure board, now with tasks and money on the same board.

### What's in it

- **TODAY** (the start tab): the day's departures, to-dos and money in one place, under net worth and this month's spending; DAY / WEEK
- **BOARD**: live countdowns, the current event glowing with a progress bar, ended departures folded away
- **Quick add**: one line becomes a task, event or spend (`Gym tomorrow 6pm for 1h`, `Lunch 180`, `Pay rent ₹15000 1st monthly`), optionally all linked
- **TASKS**: Overdue / Today / Tomorrow / Upcoming / Someday, stars, swipe to finish or push to tomorrow; bills log their payment when ticked
- **MONEY**: what's left this month and per day, category limits, net-worth graph, charts, searchable log, hide-with-dots
- **Home-screen widget**: DAY / WEEK, tick tasks and quick add from the home screen, even with the app closed
- Lines with keywords, reminders with chimes, `.ics` / Google iCal / CSV / Budget app import, backups
