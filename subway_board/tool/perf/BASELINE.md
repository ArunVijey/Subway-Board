# Speed: 2.7.1 baseline and 2.8.0 results

Measured 2026-12-01 on a Nothing Phone (2a) (Android 17, 120 Hz, so one frame
is 8.33 ms), with the real data: 138 events, 6 tasks, 1,960 transactions,
6 accounts. Raw numbers are in `baseline-2.7.1.json`.

## Results

**Cold start** (release build, `am start -W`, 6 runs): 358, 417, 425, 503,
586, 608 ms; median about 465 ms. Apple's target for comparison is about 400 ms.

**Memory** (release, Today tab, after launch): 163 MB PSS, 276 MB RSS, 36 MB graphics.

**Saving** (profile build, timeline spans in `store.dart` and `widget_bridge.dart`):

| step | runs | time on the UI thread |
|---|---|---|
| `save: encode`: `jsonEncode(s.toJson())` of the whole state | 6 | 16.8 – 23.3 ms |
| `widget: snapshot`: data for the home-screen widget | 6 | 1.5 – 6.0 ms |

**Frames** (profile build, adb swipes and taps, every frame Flutter reported):

| run | frames | build p50/p90/p99/max ms | raster p50/p90/p99/max ms | over budget | hitch ms/s |
|---|---|---|---|---|---|
| Today, day: scroll | 635 | 0.4 / 0.9 / 2.2 / 6.0 | 3.1 / 5.2 / 7.6 / 11.8 | 6 (0.9%) | 0.8 |
| Today, week: scroll | 758 | 0.5 / 2.3 / 4.2 / 31.7 | 3.4 / 6.1 / 9.7 / 16.5 | 20 (2.6%) | 3.7 |
| Board, week: scroll | 653 | 0.5 / 1.3 / 3.2 / 14.5 | 3.3 / 5.9 / 8.2 / 12.3 | 6 (0.9%) | 0.8 |
| Board, month: scroll, pick days | 734 | 0.6 / 1.2 / 5.1 / 28.6 | 3.7 / 6.0 / 8.1 / 10.5 | 11 (1.5%) | 3.8 |
| Board: switch day/week/month (saves) | 712 | 1.0 / 2.5 / 10.2 / 24.5 | 5.2 / 6.4 / 8.0 / 16.8 | 14 (2.0%) | 5.9 |
| Tasks: scroll | 617 | 0.5 / 1.9 / 4.0 / 22.4 | 2.7 / 5.7 / 8.7 / 12.3 | 10 (1.6%) | 1.5 |
| Money: scroll | 1326 | 1.9 / 2.9 / 5.8 / 14.3 | 3.3 / 5.3 / 8.7 / 13.7 | 25 (1.9%) | 2.2 |
| Switching tabs | 952 | 1.8 / 3.4 / 8.5 / 23.6 | 4.4 / 6.1 / 10.9 / 19.1 | 37 (3.9%) | 7.0 |
| Open quick add and Settings | 484 | 1.2 / 5.9 / 13.7 / 55.8 | 4.8 / 6.1 / 8.9 / 11.8 | 23 (4.8%) | 6.3 |
| Board day ↔ week, 8 saves | 873 | 1.1 / 2.8 / 9.0 / 25.0 | 5.5 / 6.9 / 8.6 / 22.8 | 24 (2.7%) | 4.8 |

A frame is over budget when its build or raster time passes 8.33 ms. Hitch
time is how far past budget those frames ran, per second recorded (Apple:
under 5 ms/s good, 5–10 a warning, over 10 critical).

## What this says

1. **Every save stalls the UI for 17–23 ms**, which is two to three dropped
   frames at 120 Hz. It encodes the whole state, 1,960 transactions and all,
   on the UI thread, then builds the widget snapshot (up to 6 ms). This is
   the biggest single cost, and it grows with the history.
2. **Opening quick add** has one frame of up to 56 ms: a visible hitch as the sheet opens.
3. **Switching tabs** sits in the warning band (7.0 ms/s), with frames up to 24 ms.
4. **Scrolling is fine everywhere**, Money included: 0.9–2.6% of frames over
   budget and hitch time under 4 ms/s.
5. **Cold start** is around Apple's 400 ms target, but not under it.

Not measured here: the once-a-minute clock redraw, and the widget's background worker.

## Targets for step 4

| what | now | target |
|---|---|---|
| UI-thread time per save | 17–23 ms + up to 6 ms | under 4 ms (encode off the UI thread) |
| Worst frame opening quick add | 56 ms | under 16 ms |
| Tab switch hitch time | 7.0 ms/s | under 5 ms/s |
| Scroll runs | ≤ 3.8 ms/s | stay under 5 ms/s |
| Cold start median | ~465 ms | under 400 ms |

## Results in 2.8.0 (step 4)

Same phone, same data, same runs. Raw numbers in `results-2.8.0.json`.

| target | 2.7.1 | 2.8.0 | met |
|---|---|---|---|
| UI-thread time per save | 17–23 ms | 1.3–3.9 ms (median 2.2) | yes, under 4 ms |
| Worst frame opening quick add | 56 ms | 15.7 ms (incl. the first open after launch) | yes, under 16 ms |
| Tab switch hitch time | 7.0 ms/s | 3.8 ms/s | yes, under 5 ms/s |
| Cold start median (release, 10 launches) | 505 ms | 373 ms | yes, under 400 ms |
| Scroll runs | ≤ 3.8 ms/s | ≤ 4.0 ms/s | yes, still under 5 |

Hitch time per run (ms/s), 2.7.1 → 2.8.0: Today day 0.8 → 0.1, Today week
3.7 → 3.4, Board week 0.8 → 2.3, Board month 3.8 → 4.0, Board view switches
5.9 → 5.8, Tasks 1.5 → 0.8, Money 2.2 → 2.0, tabs 7.0 → 3.8, opening quick add
and Settings 6.3 → 4.8, saves 4.8 → 0.7.

Cold starts (ms) — 2.7.1: 630 515 430 488 581 547 410 495 441 520;
2.8.0: 626 465 345 354 360 364 375 370 421 394 (the first of each is right
after installing).

What changed:
- **Saves**: encoded on a long-lived background isolate; the UI thread only
  copies the data across (`encodeInBackground` in store.dart). The daily
  backup is encoded the same way. The widget's data (`widget: snapshot`,
  1.5–5.8 ms, 600 ms after a save) stays on the UI thread: it reads the
  accent colour and time-zone data that only the app's own isolate has.
- **Launch**: the first frame no longer waits on the Android side, which is
  busy starting up. The data folder and the widget tap that opened the app
  come in the start arguments (MainActivity), the data file is read in one
  go, and notifications and orientation are set up alongside. Dart's part of
  the launch went from 214–688 ms to 41–60 ms.
- **Quick add**: the sheet's frame follows the keyboard without rebuilding
  the sheet (`showSheet` builds its contents once), the text is parsed once
  per change, the title memory is kept by the app, and the height-measuring
  spend form is built a frame later.
- **Tabs**: visited tabs stay alive, gated (`TabStack`): a hidden tab doesn't
  rebuild and its animations pause; it catches up once when shown, at once
  if the data or the picked day changed, otherwise after it fades in.
- **Charts**: labels are laid out once and reused (they were redone every
  frame of the draw-in).

Found along the way: an accessibility service on the phone (Wispr Flow) keeps
Flutter's semantics tree on, which costs 1–5 ms in frames that change it.

## Profiling tools

- `tool/perf/record.dart`: frame timings and the named spans.
- `tool/perf/summarise.dart`: the tables above.
- `tool/perf/cpu.dart`: CPU samples of the UI isolate, the app's own functions by
  inclusive time.
- Run tests only through `tool/test_guarded.ps1` (stops a runaway test
  before it can fill the PC's memory).

## How to measure again

1. Build a profile APK: `flutter build apk --profile --target-platform android-arm64`.
2. It comes out with the debug key. Re-sign it with the release key
   (`zipalign -p 4`, then `apksigner sign --ks <release keystore>`) and
   install with `adb install -r`. Never use `flutter run`/`install` on the
   real app: on a key mismatch they uninstall it, which wipes the data.
3. Read the VM service address from logcat (`The Dart VM service is
   listening on http://127.0.0.1:PORT/TOKEN/`), and run `adb forward tcp:PORT tcp:PORT`.
4. Run `dart run tool/perf/record.dart ws://127.0.0.1:PORT/TOKEN/ws <seconds> <out.json>`
   while doing the same swipes (fast flings, 1 s apart), then
   `dart run tool/perf/summarise.dart <out.json>...`.
5. Put the release APK back with `adb install -r`.
