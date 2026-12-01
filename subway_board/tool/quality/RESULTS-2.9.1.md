# Code quality: 2.9.1 against 2.9.0

Measured 2026-12-02 with `tool\quality\metrics.ps1 -Label 2.9.1 -Compare tool\quality\results-2.9.0.json`.
Raw numbers in `results-2.9.1.json`; how each is counted is in `BASELINE-2.9.0.md`.

| measure | 2.9.0 | 2.9.1 |
|---|---|---|
| Functions of 100+ lines | 30 | 2 (`seedDemoMoney`, `parseSvgPath`, left as they are) |
| Functions over 80 lines | 52 | 2 (the same two) |
| `dynamic` | 103 | 0 |
| Casts (`as`) | 57 | 33 |
| Catch sites | 63 | 63, each expected (with a comment saying why) or recorded in the error log |
| … empty without a comment | 7 | 0 |
| `notifyListeners()` calls | 71 | 62 |
| Widgets watching all of AppState | 30 | 0 (41 `select`s instead) |
| Dart tests | 244 | 297 |
| Kotlin tests | 0 | 14 |
| Line coverage | 63.2 % | 75.0 % |
| Dart lines in lib/ | 29,513 | 30,720 (helper signatures and doc comments) |

Analyzer: strict casts, inference and raw types, infos fatal, 0 issues.

## What changed, by step

0. Re-runnable metrics (`tool/quality/`) and this baseline.
1. `tool/check.sh` runs the tests through the memory guard (and the Kotlin
   tests); release builds stop without the release key; a GitHub Actions check.
2. The accent lives on `Pal`; no UI imports below `ui/`; App lock, calendar
   sync and preferences are their own objects; no widget watches all of AppState.
3. An in-memory error log (Settings → About); every catch triaged;
   "Could not save" says why and offers RETRY.
4. Typed JSON readers that name the bad field; save → load → save round-trip tests.
5. Long functions split into named parts.
6. Kotlin unit tests (widget data, the widget's queue, the update checksum);
   screen smoke tests; tested assumptions (saving during an App lock change,
   syncing offline).
7. `docs/ARCHITECTURE.md`; doc comments on every public item in `core/`.

Speed against 2.9.0: see `tool/perf/RESULTS-2.9.1-emulator.md`.
