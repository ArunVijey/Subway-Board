# TalkBack and Switch Access checklist

What the app needs so that it can be used without seeing the screen (TalkBack) or with one or two switches (Switch
Access), and how each item is checked. Run it before a release that changes a screen.

## Automatic: every `check.sh`

`test/a11y_guidelines_test.dart` runs Flutter's own guidelines on quick add (all three kinds), a money entry, a task,
the event form, Search and Settings:

- **Tap targets**: everything you can tap is at least 48 × 48 dp (`androidTapTargetGuideline`).
- **Names**: everything you can tap has something to read out (`labeledTapTargetGuideline`).
- **Switch rows**: a switch in a form row is read with its row ("Leave out of budgets, switch, off") and flips with a
  double tap anywhere on the row.

Other tests cover particular readings: the board's rows, the ALL DEPARTED board ("All departed. See you tomorrow. 3
departures today."), the Stability page, the tab bar.

## On the emulator: the tree audit

`tool/a11y/audit.py` reads the screen the way TalkBack and Switch Access do (the accessibility tree) and flags:

- **UNLABELLED**: a focusable thing or control with nothing to read.
- **SMALL**: a control (button, switch, field) under 48 × 48 dp. Chips cut off by the edge of a scrolling row are skipped.

```sh
python -I -X utf8 tool/a11y/audit.py board   # on whatever screen is showing
```

Walk it through: the four tabs; quick add (Task, Event, Money); a money entry; a task; the event form; Search; Settings
and each of its pages. Emulator only; never the phone you use.

### 2.14 run (emulator, API 37, dark, text 1.0)

| Screen | Found | Fixed |
|---|---|---|
| Today | The net-worth fold arrow was 30 × 30 dp | 48 dp tap area, the arrow unmoved |
| Quick add | The line you type into was 38 dp tall | 48 dp |
| Money entry | The Refund chip was 35 dp tall | 48 dp tap area, the chip unchanged |
| Money entry, task, event, money settings | Switches in form rows had no name | Read with their row; section switches carry the section's name |
| Every sheet | Fields were 47 dp tall | 48 dp |
| Board, Tasks, Money, Search, Settings and its pages | Nothing | n/a |

## By hand, on a device: TalkBack

Turn on: Settings → Accessibility → TalkBack. Swipe right / left moves to the next / previous item, double tap acts,
two-finger swipe scrolls.

1. **Board**: swipe through a day. Each departure is read once, as one item: its title, time and countdown (never
   digit by digit). Ended ones fold away behind "Show N finished departures".
2. **Today and Tasks**: each task is read with its due day. The swipes have TalkBack actions instead: "Mark done" and
   "Move to tomorrow" (TalkBack's actions menu: three-finger tap, or swipe up then right).
3. **Quick add**: the + is "Add a task, event or spend". Check that TASK / EVENT / MONEY say which one is
   chosen. Type a line: the chips under it read what they'll do ("Today", "Remind", "Work").
4. **Money**: amounts are read in full ("₹1,33,290"). With the eye hiding them, TalkBack doesn't read them either:
   "Net worth hidden" (on Today, "Amounts hidden. Tap to reveal.").
5. **Settings**: every row reads its name and value; switch rows read "switch, on/off" and flip with a double tap.
6. **ALL DEPARTED**: one item, "All departed. See you tomorrow."
7. **Back**: the back gesture and TalkBack's back (swipe down then left) close sheets and pages.

Note: commands sent with `adb shell input` go straight to the app and skip TalkBack's touch exploration, so these steps
can't be scripted from the PC. The emulator does show TalkBack running over the app, with its focus box on the screen
title (`../../docs/2.14/after/talkback-focus.png`, local only).

## By hand, on a device: Switch Access

Turn on: Settings → Accessibility → Switch Access, with two switches (for example volume up = next, volume down =
select), linear scanning.

1. Every item TalkBack reads is reached by scanning, in reading order, top to bottom.
2. Nothing needs a drag. A task's swipes are the "Mark done" and "Move to tomorrow" actions; lines, accounts and
   Money sections reorder with "Move up" / "Move down" (all in Switch Access's menu for the item). The net-worth chart
   is read as one summary; its drag only shows a day's number.
3. Sheets keep the scan inside them until closed.
4. Long-press actions (the Ends chip, a departure's menu) are offered in Switch Access's menu as "Long press".
