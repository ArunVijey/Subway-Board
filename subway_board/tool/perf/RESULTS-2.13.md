# Speed, memory and battery: 2.13.0

Measured 2026-12-04 on the **emulator** (Pixel 9 Pro XL image, x86_64), with
the preview build (profile mode, demo data). The phone itself wasn't touched:
the numbers for it come from running the same script there (see the end).
Raw numbers: `results-2.13.0-emulator-*.json`.

## Start-up

`measure.py start`, 10 cold starts (`am start -W`, force-stopped between):
1378, 1482, 1401, 1449, 1486, 1384, 1440, 1375, 3124, 1425 ms; median 1433 ms.

The emulator draws in software, so this total is mostly Android and the GPU
emulation, not the app. The app's own part is in its log line
(`startup: loaded … first frame …`): data loaded in 4–13 ms, first frame
24–63 ms after `main()` started. On the phone, 2.8.0 was 41–60 ms for the
same part and 373 ms median in total (`BASELINE.md`).

## Frames (tab switches, quick add, scrolling)

`record.dart`, 70 s: the four tabs three times round, quick add opened and
closed three times, Money scrolled down and up.

| run | frames | build p50/p90/p99/max ms |
|---|---|---|
| 2.13.0, emulator | 1045 | 1.2 / 2.3 / 5.9 / 17.3 |
| 2.9.2, emulator (earlier script) | 4002 | 1.2 / 2.0 / 3.7 / 23.2 |

UI-thread build times are the same as before. Raster times are left out:
on the emulator they measure the software renderer.

## Memory

PSS on Today, 8 s after a cold start: **124 MB** (RSS 230 MB).

| area | MB |
|---|---|
| Code (.apk, .dex, .so, .art mapped) | 38 |
| Native heap (Flutter engine, images, text layout) | 30 |
| Private other | 30 |
| System | 14 |
| Java heap | 12 |
| Fonts (.ttf mapped) | 3.5 |

The 163 MB at 2.7.1 was on the phone and includes GPU memory (36 MB
"graphics"), which the emulator reports as 0. So the emulator's 124 MB and
the phone's number don't compare; the phone needs its own reading. Fonts are
small (3.5 MB); there are no images or cached chart bitmaps worth trimming.
The budget stays **≤ 130 MB PSS on the phone**, read with `measure.py start`
each release.

## Battery

`measure.py battery-reset`, then the app in the background with the widget
on the home screen for 10 minutes, then `measure.py battery`:

- **Partial wake locks: none.** The app never kept the CPU awake.
- CPU: 184 ms in total over 10 min 32 s, all of it from the launch before.
- Alarms: one, the widget's minute tick (`widget.TICK`), which is a
  non-waking alarm: it waits until the phone is awake anyway, so **0 wakeups**.
- Scheduled jobs: none.

A full day can only be measured on the phone (see below). From the code, the
app runs nothing in the background except the widget's tick and the
reminders the user set.

## On the phone

Nothing is installed or cleared; it reads the app as it is:

```
python tool/perf/measure.py start -s <serial> --out results-2.13.0-phone-start.json
python tool/perf/measure.py battery-reset -s <serial>
# … a normal day with the phone unplugged …
python tool/perf/measure.py battery -s <serial> --out results-2.13.0-phone-battery.json
```

Compare with `BASELINE.md`: cold start median 373 ms (2.8.0), PSS 163 MB (2.7.1).
