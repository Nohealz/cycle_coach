#!/usr/bin/env bash
# Build only. Distribution remains an explicit App Store Connect step.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ "$(uname -s)" != Darwin ]]; then
  echo 'Use a macOS runner with Xcode and Flutter.' >&2
  exit 1
fi
flutter --version
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
node --test test/music_kit_helper.test.cjs test/testflight_feed.test.mjs
plutil -lint ios/Runner/Info.plist
case "${1:-check}" in
  check)
    flutter build ios --release --no-codesign --no-pub
    ;;
  archive)
    : "${BUILD_NUMBER:?Supply an unused App Store Connect build number}"
    opts=()
    if [[ -n "${EXPORT_OPTIONS_PLIST:-}" ]]; then
      opts+=("--export-options-plist=$EXPORT_OPTIONS_PLIST")
    fi
    flutter build ipa --release --no-pub --build-number="$BUILD_NUMBER" ${opts[@]+"${opts[@]}"}
    ls build/ios/ipa/*.ipa
    ;;
  *)
    echo 'Usage: bash tool/ios_beta.sh [check|archive]' >&2
    exit 2
    ;;
esac
