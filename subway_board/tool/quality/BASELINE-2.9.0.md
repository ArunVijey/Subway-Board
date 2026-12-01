# Code quality: 2.9.0 baseline

Measured 2026-12-01 at tag v2.9.0 (e65bf13) with `tool\quality\metrics.ps1 -Label 2.9.0 -List`.
Raw numbers, with every long function, catch site, watcher and per-file coverage, are in
`results-2.9.0.json`. Re-measure later with
`tool\quality\metrics.ps1 -Compare tool\quality\results-2.9.0.json`.

| measure | 2.9.0 |
|---|---|
| Dart lines in lib/ (88 files) | 29,513 |
| Dart lines in test/ | 6,842 |
| Functions of 100+ lines | 30 |
| Functions over 80 lines (the step 5 target) | 52 |
| Catch sites | 63 |
| … with an empty body | 10 (7 of them without even a comment) |
| … without an `on` type | 2 |
| `dynamic` | 103 |
| Casts (`as`) | 57 |
| `notifyListeners()` calls | 71 |
| Widgets watching all of AppState (`context.watch<AppState>()`) | 30 |
| `context.select<AppState, …>` / `Selector<AppState, …>` | 10 |
| Kotlin lines (main) | 2,028 |
| Kotlin catch sites | 20 |
| Kotlin tests | 0 |
| Dart tests | 244 pass, 0 fail, 2 skipped |
| Line coverage (lib/) | 63.2 % |

## How each number is counted

All Dart numbers come from the parsed source (package:analyzer), so words in
comments and strings never count. That is why some differ from the earlier
grep-based counts:

- **Functions**: top-level functions, local functions, methods and
  constructors, from the first line after the doc comment to the closing brace.
  Closures passed as arguments count as part of the function they sit in.
- **Catch sites**: every `catch` clause. Empty means no statements; a comment
  alone still counts as empty, and is shown separately.
- **`dynamic`**: every use of the keyword. The earlier 84 counted lines that
  mention it, and some lines use it twice.
- **Casts**: `as` expressions only. The earlier 180 also counted `import … as`
  and the English word "as" in comments.
- **Watchers**: `context.watch<AppState>()`, `Provider.of<AppState>(context)`
  without `listen: false`, and `Consumer<AppState>`, grouped by the class they
  sit in.
- **Coverage**: `flutter test --coverage` through `tool\test_guarded.ps1`;
  lines found and hit across lib/, per lcov.

## Least-covered files (lines missed)

| missed | covered | file |
|---|---|---|
| 224 | 0 % | lib/ui/money_goals.dart |
| 219 | 13 % | lib/app/store_sync.dart |
| 214 | 25 % | lib/app/store_money.dart |
| 198 | 1 % | lib/ui/money_accounts.dart |
| 190 | 1 % | lib/ui/money_data.dart |
| 189 | 2 % | lib/ui/shell.dart |
| 184 | 59 % | lib/ui/money_charts.dart |
| 179 | 1 % | lib/ui/money_categories.dart |
| 178 | 9 % | lib/ui/lines.dart |
| 175 | 44 % | lib/app/store_events.dart |
| 170 | 0 % | lib/ui/money_txn_list.dart |
| 159 | 4 % | lib/ui/accent.dart |
| 158 | 1 % | lib/ui/search.dart |
| 154 | 0 % | lib/ui/money_pages.dart |
| 148 | 0 % | lib/ui/money_plans.dart |
