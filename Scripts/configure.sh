#!/bin/bash
# One-time setup: point the project at YOUR GitHub repository.
#   Scripts/configure.sh <github-username> [repo-name]
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="${1:?usage: Scripts/configure.sh <github-username> [repo-name]}"
REPO="${2:-notchly}"
PLACEHOLDER="OWN""ER/notchly"      # split so this script never rewrites itself

FILES="$(grep -rlI "$PLACEHOLDER" --exclude-dir=.git --exclude-dir=build --exclude-dir=dist . || true)"
[ -n "$FILES" ] || { echo "Nothing to configure (already done?)."; exit 0; }
for f in $FILES; do
  sed -i.bak "s#$PLACEHOLDER#$NAME/$REPO#g" "$f" && rm -f "$f.bak"
done
echo "✓ Configured for github.com/$NAME/$REPO"
