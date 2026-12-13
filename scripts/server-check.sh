#!/usr/bin/env bash
# Has SirisOS (the server) moved on since the app last checked, or got something waiting on its "For the app" list?
# Run at the start of each session here (CLAUDE.md). It replaces the daily "SirisOS watch" GitHub Action (until 0.13),
# which opened a sirisos-sync issue: this repo uses no GitHub Actions now.
set -euo pipefail
cd "$(dirname "$0")/.."

raw=https://raw.githubusercontent.com/bradmairs/SirisOS/main
latest="$(curl -fsSL "$raw/VERSION" | tr -d '[:space:]')"
known="$(tr -d '[:space:]' < SERVER_VERSION)"
todo="$(curl -fsSL "$raw/docs/apple-app.md" | grep -E '^- \[ \]' || true)"
echo "SirisOS is at $latest; the app last checked $known (SERVER_VERSION)."
if [ "$latest" != "$known" ]; then
  echo "Release notes since then: https://github.com/bradmairs/SirisOS/tree/main/docs/releases"
fi
if [ -n "$todo" ]; then
  echo "For the app (SirisOS docs/apple-app.md):"
  echo "$todo"
else
  echo "Nothing waiting on the For the app list."
fi
