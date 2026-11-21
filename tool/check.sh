#!/usr/bin/env bash
# Everything CI runs. Must pass before a milestone is "done".
set -euo pipefail
cd "$(dirname "$0")/.."
flutter pub get
dart format --output=none --set-exit-if-changed lib test example/lib
flutter analyze
flutter test
