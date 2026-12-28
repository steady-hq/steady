#!/usr/bin/env bash
# Runs everything CI runs, in the same order. Usage: scripts/check.sh
set -euo pipefail
cd "$(dirname "$0")/.."

echo "== pub get";      flutter pub get >/dev/null
echo "== format";       dart format --output=none --set-exit-if-changed .
echo "== analyze";      flutter analyze
echo "== import lint";  dart run import_lint
echo "== shipped";      dart run shipped_packages --check
echo "== content";      python3 content/tool/validate_snacks.py && python3 -m unittest discover -s content/tool
echo "== ios release"; python3 tools/ios_release/check_ios_release.py && python3 -m unittest discover -s tools/ios_release
echo "== android release"; python3 -m unittest discover -s tools/android_release
echo "== build flags"; python3 -m unittest discover -s tools/build_flags
scripts/test.sh
