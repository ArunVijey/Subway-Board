#!/usr/bin/env bash
# The quality gate: run before every commit and every release.
# Fails on any formatting change, any analyzer finding (infos included), or any failing test.
set -euo pipefail
cd "$(dirname "$0")/.."
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test
