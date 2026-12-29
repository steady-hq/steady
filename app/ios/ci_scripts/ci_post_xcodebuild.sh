#!/bin/bash
# Xcode Cloud: checks the signed app before it goes to App Store Connect.
#
# Runs after xcodebuild. For the Archive action Xcode Cloud has signed the
# app for the App Store by now (CI_APP_STORE_SIGNED_APP_PATH). Xcode Cloud
# uploads the build whatever this script returns, so it reports problems as
# warnings in the build log and never fails the build.
set -uo pipefail
problems=0

app_dir="${CI_APP_STORE_SIGNED_APP_PATH:-}"
if [ -z "$app_dir" ]; then
  echo "Not an App Store archive; nothing to check."
  exit 0
fi
# shellcheck disable=SC1091
. "$CI_PRIMARY_REPOSITORY_PATH/.xcode-cloud-build" || { echo "warning: no build info from ci_post_clone.sh" >&2; exit 0; }

# The export folder holds the signed .ipa (or, in some Xcode versions, the
# .app itself); unpack the .ipa to read the app inside it.
echo "Signed export in $app_dir:"; ls -la "$app_dir" || true
app=$(find "$app_dir" -maxdepth 3 -name '*.app' -type d | head -1)
if [ -z "$app" ]; then
  ipa=$(find "$app_dir" -maxdepth 2 -name '*.ipa' -type f | head -1)
  [ -n "$ipa" ] || { echo "warning: no .app or .ipa in $app_dir; nothing checked" >&2; exit 0; }
  unpacked=$(mktemp -d)
  unzip -q "$ipa" -d "$unpacked"
  app=$(find "$unpacked/Payload" -maxdepth 1 -name '*.app' -type d | head -1)
fi
[ -d "$app" ] || { echo "warning: no app found in the signed export; nothing checked" >&2; exit 0; }
echo "Checking $app"
plist="$app/Info.plist"
appex="$app/PlugIns/SteadyWidgets.appex"
fail() { echo "warning: $*" >&2; problems=$((problems + 1)); }
read_plist() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true; }

[ "$(read_plist "$plist" CFBundleShortVersionString)" = "$version" ] || fail "CFBundleShortVersionString is not $version"
[ "$(read_plist "$plist" ITSAppUsesNonExemptEncryption)" = "false" ] || fail "ITSAppUsesNonExemptEncryption must be false"
sdk=$(read_plist "$plist" DTSDKName)
sdk_major=$(echo "$sdk" | sed -n 's/^iphoneos\([0-9]*\).*/\1/p')
[ "${sdk_major:-0}" -ge 27 ] || fail "built with $sdk; App Store Connect needs the iOS 27 SDK or later"
echo "Built with $sdk ($(xcodebuild -version | head -1))"

# The widget extension rides inside the app with the same version.
[ -d "$appex" ] || fail "SteadyWidgets.appex is missing from the app"
[ "$(read_plist "$appex/Info.plist" CFBundleShortVersionString)" = "$version" ] || fail "widget version differs from $version"
[ "$(read_plist "$appex/Info.plist" CFBundleVersion)" = "$(read_plist "$plist" CFBundleVersion)" ] || fail "widget build number differs from the app's"

# The watch app rides in the app, its complications in the watch app, all
# with the same version and build.
watch="$app/Watch/SteadyWatch.app"
complications="$watch/PlugIns/SteadyWatchWidgets.appex"
for bundle in "$watch" "$complications"; do
  name=$(basename "$bundle")
  [ -d "$bundle" ] || { fail "$name is missing from the app"; continue; }
  [ "$(read_plist "$bundle/Info.plist" CFBundleShortVersionString)" = "$version" ] || fail "$name version differs from $version"
  [ "$(read_plist "$bundle/Info.plist" CFBundleVersion)" = "$(read_plist "$plist" CFBundleVersion)" ] || fail "$name build number differs from the app's"
done

# A store build must not declare a feature it leaves out.
python3 "$CI_PRIMARY_REPOSITORY_PATH/public/tools/build_flags/build_flags.py" verify \
  --profile "$profile" --root "$CI_PRIMARY_REPOSITORY_PATH/public" "$app" || fail "the $profile build declares a feature it leaves out"

# Entitlements: HealthKit on the app, and the keychain groups spelled out
# for the team, so the app and the widgets, and the watch app and its
# complications, share their snapshot (26.12.1: a wildcard group left the
# widgets empty).
entitlements() { codesign -d --entitlements - --xml "$1" 2>/dev/null | plutil -convert json -o - - ; }
app_ent=$(entitlements "$app")
widget_ent=$(entitlements "$appex")
watch_ent=$(entitlements "$watch")
complications_ent=$(entitlements "$complications")
team="${CI_TEAM_ID:-}"
left_out=$(python3 "$CI_PRIMARY_REPOSITORY_PATH/public/tools/build_flags/build_flags.py" removals \
  --profile "$profile" --root "$CI_PRIMARY_REPOSITORY_PATH/public")
python3 - "$team" "$app_ent" "$widget_ent" "$watch_ent" "$complications_ent" "$profile" "$left_out" <<'PY' || fail "entitlements check"
import json, sys
team = sys.argv[1]
app, widget, watch, complications = (json.loads(a) if a.strip() else {} for a in sys.argv[2:6])
base = "io.github.aliaksandrkazarez.steady"
problems = []
profile, left_out = sys.argv[6], json.loads(sys.argv[7] or "{}").get("entitlements", [])
problems += ["a %s build must not carry the entitlement %s" % (profile, e) for e in left_out if e in app]
nfc = "com.apple.developer.nfc.readersession.formats"
if nfc not in left_out and "TAG" not in app.get(nfc, []):
    problems.append("the app lacks the NFC tag reading entitlement, so it can't scan a sensor")
if app.get("com.apple.developer.healthkit") is not True:
    problems.append("the app lacks the HealthKit entitlement")
if app.get("com.apple.developer.healthkit.background-delivery") is not True:
    print("warning: no HealthKit background delivery: widgets only update while Steady is open")
for name, got, own in (
    ("app", app, base),
    ("widgets", widget, base + ".widgets"),
    ("watch app", watch, base + ".watchkitapp"),
    ("watch complications", complications, base + ".watchkitapp.widgets"),
):
    want = ["%s.%s" % (team, own), "%s.%s.shared" % (team, base)]
    groups = got.get("keychain-access-groups")
    if groups != want:
        problems.append("%s keychain groups are %r, not %r" % (name, groups, want))
    else:
        print("%s: keychain groups %s" % (name, ", ".join(groups)))
if problems:
    sys.exit("warning: " + "; ".join(problems))
PY
if [ "$problems" -eq 0 ]; then
  echo "Steady $version ($(read_plist "$plist" CFBundleVersion)) checked: all good."
else
  echo "warning: Steady $version ($(read_plist "$plist" CFBundleVersion)): $problems check(s) failed, see the warnings above."
fi
exit 0
