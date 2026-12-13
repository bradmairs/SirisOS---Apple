#!/usr/bin/env bash
# After a pull request that changed VERSION is merged: tag v<version> on main and publish the GitHub release, with
# docs/releases/<version>.md as its notes. Needs `gh`, signed in. Does nothing if the release is already there.
# (A GitHub Actions job until 0.13; like SETSTRA, this repo uses no GitHub Actions: Xcode Cloud does the checks.)
#
#   scripts/release.sh            # the version in VERSION, at main's latest commit
#   scripts/release.sh <sha>      # at a given commit
set -euo pipefail
cd "$(dirname "$0")/.."

repo="${SIRISOS_APPLE_REPO:-bradmairs/SirisOS---Apple}"
v="$(tr -d '[:space:]' < VERSION)"
sha="${1:-$(gh api "repos/$repo/commits/main" --jq .sha)}"

if gh api "repos/$repo/releases/tags/v$v" >/dev/null 2>&1; then
  echo "v$v is already released."
  exit 0
fi
notes="docs/releases/$v.md"
body="$([ -f "$notes" ] && cat "$notes" || echo "SirisOS Apple $v")"
gh api "repos/$repo/releases" -f tag_name="v$v" -f target_commitish="$sha" -f name="SirisOS Apple $v" -f body="$body" \
  --jq '"Released " + .tag_name + ": " + .html_url'
