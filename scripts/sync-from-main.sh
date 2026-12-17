#!/bin/sh
# Sync ios/ from the main (private) routesearch checkout into this mirror.
# Usage: scripts/sync-from-main.sh /path/to/routesearch-checkout
set -eu
SRC="${1:?usage: sync-from-main.sh /path/to/routesearch-checkout}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
[ -d "$SRC/ios/RouteSearch" ] || { echo "error: $SRC/ios/RouteSearch not found" >&2; exit 1; }

rsync -a --delete \
  --exclude 'ci_scripts' \
  "$SRC/ios/" "$ROOT/ios/"
# ci_scripts lives only in this mirror; restore it after rsync --delete
mkdir -p "$ROOT/ios/ci_scripts"
cp "$ROOT/scripts/ci_post_clone.sh" "$ROOT/ios/ci_scripts/ci_post_clone.sh"
chmod +x "$ROOT/ios/ci_scripts/ci_post_clone.sh"

cp "$SRC/.github/workflows/build-ios.yml" "$ROOT/.github/workflows/build-ios.yml"
cp "$SRC/.github/workflows/testflight.yml" "$ROOT/.github/workflows/testflight.yml"
echo "synced from $SRC"
cd "$ROOT" && git status --short
