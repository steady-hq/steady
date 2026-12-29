#!/bin/bash
# Xcode Cloud: prepares the Flutter app for the Archive action.
#
# Xcode Cloud runs this right after it clones the repository and before it
# runs xcodebuild on ios/Runner.xcworkspace. Builds are started by a tag
#
#   xcode-cloud/<kind>/<version>/<yymmddHHMMSS>[-pr<n>]
#
# kind is main, branch or store; version is the CalVer YY.M.N the build
# carries (picked by whoever made the tag, after asking App Store Connect
# which versions are closed). A store build leaves out what the store
# profile doesn't ship (tools/build_flags); every other build is a test
# build. The build number is Xcode Cloud's own (CI_BUILD_NUMBER).
#
# No secrets are needed or read here: Xcode Cloud signs with the team's
# cloud-managed certificate after the archive is made.
set -euo pipefail

# Same Flutter as CI and the contributing guide (CONTRIBUTING.md).
FLUTTER_VERSION=3.50.1

TAG_PATTERN='^xcode-cloud/(main|branch|store)/([1-9][0-9]*\.[1-9][0-9]*\.(0|[1-9][0-9]*))/[0-9]{12}(-pr[0-9]+)?$'
tag="${CI_TAG:-}"
if [[ ! "$tag" =~ $TAG_PATTERN ]]; then
  echo "error: this workflow builds only tags xcode-cloud/<kind>/<version>/<time>, got '${tag:-no tag}'." >&2
  exit 1
fi
kind="${BASH_REMATCH[1]}"
version="${BASH_REMATCH[2]}"
profile=test
[ "$kind" = store ] && profile=store
number="${CI_BUILD_NUMBER:?Xcode Cloud sets CI_BUILD_NUMBER}"
[[ "$number" =~ ^[0-9]+$ ]] || { echo "error: build number '$number' is not an integer" >&2; exit 1; }
echo "Steady $version ($number), $kind build, profile $profile, commit ${CI_COMMIT:-?}"

root="${CI_PRIMARY_REPOSITORY_PATH:?}/public"
[ -f "$root/app/pubspec.yaml" ] || { echo "error: no app at $root/app" >&2; exit 1; }

# Flutter from its release tag, nothing cached between builds.
export HOMEBREW_NO_AUTO_UPDATE=1
git clone --quiet --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$HOME/flutter"
export PATH="$HOME/flutter/bin:$PATH"
flutter config --no-analytics >/dev/null
flutter precache --ios
flutter --version

cd "$root"
# Leave out the iOS setup and plugins of every feature this profile doesn't
# build, before the packages are resolved.
python3 tools/build_flags/build_flags.py strip --profile "$profile"
flutter pub get

cd app
# One --dart-define per line (macOS bash 3 has no mapfile).
flags=($(python3 ../tools/build_flags/build_flags.py defines --profile "$profile" --root ..))
# Test builds may carry defines that are not part of this project: one
# KEY=VALUE per line, no spaces, in a file next to it.
extra="$CI_PRIMARY_REPOSITORY_PATH/build-config/test.defines"
if [ "$profile" = test ] && [ -f "$extra" ]; then
  while IFS= read -r line; do
    [[ "$line" =~ ^STEADY_[A-Z0-9_]+=[^[:space:]]+$ ]] && flags+=("--dart-define=$line")
  done < "$extra"
fi
echo "Profile $profile: ${flags[*]%%=http*}"
# Writes ios/Flutter/Generated.xcconfig (version, build number, defines)
# for the xcodebuild archive that Xcode Cloud runs next. No signing here:
# Xcode Cloud has no certificate yet and signs after the archive.
flutter build ios --config-only --release --no-codesign \
  --build-name="$version" --build-number="$number" \
  --dart-define=STEADY_VERSION="$version ($number)" "${flags[@]}"

# Automatic signing needs the team; Xcode Cloud names it. Release.xcconfig
# includes this file when it exists (it is ignored by git).
echo "DEVELOPMENT_TEAM = ${CI_TEAM_ID:?Xcode Cloud sets CI_TEAM_ID}" > ios/Flutter/ci_team.xcconfig

# Xcode Cloud builds with automatic package resolution off, so resolve the
# Swift packages of the plugins (Flutter/ephemeral) now; this writes
# Package.resolved if any of them pulls a remote package.
(cd ios && xcodebuild -resolvePackageDependencies -workspace Runner.xcworkspace -scheme Runner >/dev/null)

# For ci_post_xcodebuild.sh.
cat > "$CI_PRIMARY_REPOSITORY_PATH/.xcode-cloud-build" <<EOF
kind=$kind
version=$version
profile=$profile
number=$number
EOF
