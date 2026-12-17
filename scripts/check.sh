#!/usr/bin/env bash
# The quick checks every pull request must pass, on Linux or a Mac: the version and its release notes, no committed
# .xcodeproj, no iCloud "Name 2.ext" copies, and SERVER_VERSION readable. Run before every push. Xcode Cloud runs it on
# every build, pull request or merge (ci_scripts/ci_post_clone.sh). Fine to run by hand.
set -euo pipefail
cd "$(dirname "$0")/.."

v="$(tr -d '[:space:]' < VERSION)"
echo "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "VERSION isn't Section.Feature.Fix: $v"; exit 1; }
[ -s "docs/releases/$v.md" ] || { echo "docs/releases/$v.md is missing: run scripts/bump-version.sh"; exit 1; }
grep -q "MARKETING_VERSION: \"$v\"" project.yml || { echo "project.yml's MARKETING_VERSION isn't $v"; exit 1; }
if git ls-files | grep -q '\.xcodeproj/'; then echo "Never commit an .xcodeproj"; exit 1; fi
if git ls-files | grep -Eq ' [0-9]+(\.[^/]*)?$'; then echo "iCloud copies are committed:"; git ls-files | grep -E ' [0-9]+(\.[^/]*)?$'; exit 1; fi
tr -d '[:space:]' < SERVER_VERSION | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "SERVER_VERSION isn't a version"; exit 1; }
echo "Checks passed for SirisOS Apple $v."
