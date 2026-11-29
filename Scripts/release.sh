#!/bin/bash
# Cut a release. Commits everything, bumps VERSION, tags, pushes. GitHub Actions builds and publishes it,
# and every installed copy of Notchly is notified.
#   Scripts/release.sh 1.1.0
set -euo pipefail
cd "$(dirname "$0")/.."

V="${1:?usage: Scripts/release.sh X.Y.Z}"
[[ "$V" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must look like 1.2.3" >&2; exit 2; }
git rev-parse --git-dir >/dev/null 2>&1 || { echo "Not a git repository." >&2; exit 1; }
if git rev-parse -q --verify "refs/tags/v$V" >/dev/null; then echo "Tag v$V already exists." >&2; exit 1; fi

echo "$V" > VERSION
git add -A
git diff --cached --quiet || git commit -m "Release v$V"
git tag -a "v$V" -m "Notchly $V"
git push origin HEAD "v$V"

echo "✓ v$V pushed. GitHub Actions is building it now — watch the Actions tab."
