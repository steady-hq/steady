#!/usr/bin/env bash
# Runs the test suite of every package in the workspace.
#   scripts/test.sh            all tests
#   scripts/test.sh --unit     pure Dart packages only (fast)
# Extra flags after the mode go to `flutter test` (e.g. --update-goldens).
set -euo pipefail
cd "$(dirname "$0")/.."

mode=${1:-all}; [[ $mode == --* ]] && shift || mode=all

dart_pkgs=(
  packages/rating_moments
  packages/steady_core
  packages/steady_features
  packages/steady_data
  packages/sources/source_demo
  packages/sources/source_librelinkup
  packages/sources/source_libre3_ble
  tools/import_lint
  tools/shipped_packages
)
flutter_pkgs=(
  packages/steady_ui
  packages/sources/source_health
  packages/sensor_radio
  app
)

for p in "${dart_pkgs[@]}"; do
  echo "== unit: $p"
  (cd "$p" && dart test --reporter=compact)
done
[[ $mode == --unit ]] && exit 0

for p in "${flutter_pkgs[@]}"; do
  echo "== flutter: $p (widget, golden, headless e2e)"
  (cd "$p" && flutter test --reporter=compact "$@")
done
