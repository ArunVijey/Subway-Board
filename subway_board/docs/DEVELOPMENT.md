# Developing Subway Board

How to build, test and release the app. For how the code fits together (data, state, screens, widget, sync), read
[ARCHITECTURE.md](ARCHITECTURE.md) first.

## Setup

- Flutter 3.47 (stable) and the Android SDK. Java 17 for the Gradle build.
- Commands below run from `subway_board/`.
- If Gradle fails with `BindException: Address already in use`, set
  `JAVA_TOOL_OPTIONS=-Djava.net.preferIPv4Stack=true`.

## The quality gate

Run before every commit and every release:

```sh
bash tool/check.sh
```

It fails on any formatting change (`dart format -l 120`), any analyzer finding (infos included, with strict casts,
inference and raw types), a function over 80 lines or a file over 1,000 (two known exceptions), any failing Dart test,
or any failing Kotlin unit test. GitHub Actions runs the same checks on
every push (`.github/workflows/check.yml`).

### Tests

Run them through the memory guard, never plain `flutter test`:

```powershell
powershell -ExecutionPolicy Bypass -File tool\test_guarded.ps1                     # all
powershell -ExecutionPolicy Bypass -File tool\test_guarded.ps1 test\money_test.dart  # one file
```

The guard stops the run if a test process passes 3 GB, free memory drops below 15%, or the run takes over 10 minutes.
A runaway test once filled the PC's memory and crashed Windows. Close the emulator and stop Gradle
(`android\gradlew --stop`) before a full run on a busy machine, or the guard may stop it early.

Things worth knowing:

- The tests assume India time (UTC+5:30); CI sets `TZ=Asia/Kolkata`.
- `test/parity_test.dart` replays fixtures recorded from the original web app, frozen as a regression check for the
  iCal, repeat and line rules.
- `test/real_budget_test.dart` and the Cashew CSV test only run when `BUDGET_FILE` / `CASHEW_FILE` point at real exports.
- The Kotlin tests (widget data, the widget's action queue, the updater's checksum) run with
  `cd android && ./gradlew :app:testDebugUnitTest`.
- `test/goldens_test.dart` compares the chips, board rows, task rows and quick add, light and dark, with pictures in
  `test/goldens/`. They run on Windows only (text is drawn slightly differently on CI's Linux). After a change that's
  meant to move pixels, run `flutter test --update-goldens test/goldens_test.dart`, look at the new pictures, and commit
  them with the change.
- Accessibility: `test/a11y_guidelines_test.dart` checks tap targets and names; `tool/a11y/audit.py` reads the screen
  on the emulator the way TalkBack does. The full list is in [`A11Y-CHECKLIST.md`](A11Y-CHECKLIST.md).

## Running it

**Never `flutter run` or `flutter install` over the real app on a phone.** If the signing key doesn't match, they
uninstall it first, and that deletes its data. Use the preview build instead, which installs next to the real app:

```sh
flutter build apk --release --target-platform android-arm64 --android-project-arg=preview=true --dart-define=DEMO=true
```

It's `com.arunvijey.subwayboard.preview`, named "Board β", and opens on a sample day (✕ in the top bar clears it). For
the x86_64 emulator use `--target-platform android-x64` (and `--profile` for a build signed with the debug key).

## Releasing

1. Bump `version:` in `pubspec.yaml` and `kAppVersion` in `lib/ui/settings_about.dart`, and add the release to
   `CHANGELOG.md` (the same text as the release notes, without the install steps).
2. Pass the gate (`bash tool/check.sh`).
3. Build the signed, obfuscated APK and keep the symbols:

   ```sh
   flutter build apk --release --target-platform android-arm64 --obfuscate --split-debug-info=../dist/symbols-vX.Y.Z+N
   ```

   Release builds stop without `android/key.properties`, so a release can't go out with the debug key. Check the
   certificate with `apksigner verify --print-certs`: the SHA-256 starts with `4282686017ad`.
4. Tag `vX.Y.Z`, push, and make a GitHub release with **both** of these files, named exactly:
   - `SubwayBoard-X.Y.Z.apk`
   - `SubwayBoard-X.Y.Z.apk.sha256` (`<hex>  SubwayBoard-X.Y.Z.apk`)

   Put `SHA-256: \`<hex>\`` in the notes. **Check for updates** reads the latest release from
   `ArunVijey/Subway-Board`. If the API is rate-limited, it falls back to those fixed file names. It installs only if
   the checksum matches.

To read a crash trace from an obfuscated build:
`flutter symbolize -i <trace> -d ../dist/symbols-vX.Y.Z+N/app.android-arm64.symbols`.

## Measuring

- **Speed**: `tool/perf/` records frame timings and CPU samples from a profile build over the VM service. The method,
  the phone baseline and the targets are in [`tool/perf/BASELINE.md`](../tool/perf/BASELINE.md).
- **Code quality**: `tool/quality/metrics.ps1` counts long functions, `dynamic`, casts, catch sites, rebuild watchers
  and coverage, and compares two runs. See [`tool/quality/RESULTS-2.9.1.md`](../tool/quality/RESULTS-2.9.1.md).

## Assets

- **Fonts**: `assets/fonts/` holds subsets of the full files in `tool/fonts-full/`. `tool/fonts/trim_inter.py` trims
  Inter's axes, and `tool/fonts/add_rupee.py` draws ₹ into Barlow from Inter. A character outside the subset falls
  back to the system font.
- **Type**: every text style comes from the `Typo` scale in `lib/ui/theme.dart`. `test/type_scale_test.dart` fails on a
  raw `fontSize` anywhere else, unless it's marked `// type-scale: <why>`.
- **Icons**: the SVGs in `assets/icon/` are the sources. Render them to the 1024×1024 PNGs next to them, then
  `dart run flutter_launcher_icons`. In-app icons are SVG path data in `lib/ui/icons.dart`.
- **Chimes**: OGG files in `android/app/src/main/res/raw/`, made from the WAV masters in `tool/sounds/`.
