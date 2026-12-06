#!/usr/bin/env bash
# Bump the version (Section.Feature.Fix): fix +0.0.1, feature +0.1.0, section +1.0.0.
# Updates VERSION and project.yml's MARKETING_VERSION, adds 1 to the build number,
# and starts docs/releases/<version>.md for you to fill in.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
kind="${1:-}"
IFS=. read -r major minor patch < VERSION
case "$kind" in
  fix) patch=$((patch + 1)) ;;
  feature) minor=$((minor + 1)); patch=0 ;;
  section) major=$((major + 1)); minor=0; patch=0 ;;
  *) echo "usage: scripts/bump-version.sh fix|feature|section" >&2; exit 2 ;;
esac
new="$major.$minor.$patch"
old="$(cat VERSION)"
echo "$new" > VERSION
build="$(sed -n 's/^ *CURRENT_PROJECT_VERSION: "\([0-9]*\)"/\1/p' project.yml)"
sed -i.bak -e "s/MARKETING_VERSION: \"$old\"/MARKETING_VERSION: \"$new\"/" \
  -e "s/CURRENT_PROJECT_VERSION: \"$build\"/CURRENT_PROJECT_VERSION: \"$((build + 1))\"/" project.yml
rm -f project.yml.bak
[ -f "docs/releases/$new.md" ] || printf '# SirisOS Apple %s\n\n- \n' "$new" > "docs/releases/$new.md"
echo "SirisOS Apple $old -> $new (fill in docs/releases/$new.md)"
