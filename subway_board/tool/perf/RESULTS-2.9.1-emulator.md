# Speed: 2.9.1 against 2.9.0 (emulator spot check)

A check that the 2.9.1 refactor (the AppState split, narrowed rebuilds,
split build methods) costs nothing. Not comparable with the phone numbers in
`BASELINE.md`.

**How**: profile builds of the preview app (`--android-project-arg=preview=true
--dart-define=DEMO=true`) from v2.9.0 and from the 2.9.1 branch, on the
Pixel 9 Pro XL emulator (x86_64), the same demo data. Each run records 75 s
with `record.dart` while the same adb script plays: scrolling Today, Board,
Tasks and Money (flings down and up), switching between the four tabs twice,
and opening quick add from Today and Board. Runs alternate old, new, old, new.

| run | frames | build p50/p90/p99/max ms |
|---|---|---|
| 2.9.0, 1 | 980 | 1.2 / 2.8 / 6.9 / 21.0 |
| 2.9.1, 1 | 975 | 1.3 / 2.8 / 7.5 / 22.2 |
| 2.9.0, 2 | 972 | 1.2 / 3.0 / 8.0 / 23.0 |
| 2.9.1, 2 | 984 | 1.2 / 2.8 / 7.6 / 25.8 |

**Reading it**: UI-thread build times are the same within run-to-run noise.
Raster times are left out: the emulator draws in software (about 66 ms a
frame for both builds), so they say nothing about the phone.

The narrowed rebuilds mostly pay off where this script doesn't look: toasts,
the lock and sync status no longer rebuild every screen and row.

## 2.9.2 (tab switch without the second entrance)

2.9.2 rebuilds a page as it starts to fade in instead of after. Same script,
fresh install per run, runs alternating (the first 2.9.1 run, 590 frames, had
nothing live on the board and is left out):

| run | frames | build p50/p90/p99/max ms |
|---|---|---|
| 2.9.2, 1 | 4002 | 1.2 / 2.0 / 3.7 / 23.2 |
| 2.9.1, 1 | 4053 | 1.2 / 2.0 / 4.1 / 19.4 |
| 2.9.2, 2 | 3992 | 1.2 / 2.0 / 3.8 / 12.7 |
| 2.9.1, 2 | 4020 | 1.2 / 2.1 / 4.6 / 15.2 |

The same within noise.
