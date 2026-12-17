#!/bin/sh
# Xcode Cloud / CI: set build number from CI_BUILD_NUMBER when available.
set -eu
if [ -n "${CI_BUILD_NUMBER:-}" ]; then
  cd "$(dirname "$0")/.."
  # CURRENT_PROJECT_VERSION is overridden at archive time in the TestFlight
  # workflow; this keeps Xcode Cloud builds monotonic as well.
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${CI_BUILD_NUMBER}" RouteSearch/Info.plist 2>/dev/null || true
  echo "Build number set to ${CI_BUILD_NUMBER}"
fi
