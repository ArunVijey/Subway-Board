#!/usr/bin/env bash
# The quality gate: run before every commit and every release.
# Fails on any formatting change, any analyzer finding (infos included), or any failing test.
# The tests run through tool/test_guarded.ps1, never plain `flutter test`: a
# runaway test once filled all the PC's memory and crashed Windows.
set -euo pipefail
cd "$(dirname "$0")/.."
dart format --output=none --set-exit-if-changed -l 120 lib test
flutter analyze --fatal-infos
# tool/quality is its own package (it needs package:analyzer), so it gets its own format and analyze.
(cd tool/quality && dart pub get >/dev/null && dart format --output=none --set-exit-if-changed . && dart analyze --fatal-infos && dart run metrics.dart --root ../.. --gate)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tool/test_guarded.ps1
# Kotlin JVM unit tests (the widget's data and queue, the updater's checksum).
(cd android && JAVA_TOOL_OPTIONS=-Djava.net.preferIPv4Stack=true ./gradlew :app:testDebugUnitTest --console=plain -q)
