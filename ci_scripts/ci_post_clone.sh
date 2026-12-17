#!/bin/sh
# Xcode Cloud runs this after cloning, for every workflow.
#
# It's the app's CI: the quick checks and SirisKit's tests here, then Xcode Cloud builds the iPhone and Watch apps.
# A failure stops the build: a pull request's check goes red, and a merge to main never reaches TestFlight.
# (Until 0.13 that was a GitHub Actions macOS job; like SETSTRA, this repo uses no GitHub Actions.)
#
# 0.14.1: on every build, not only pull requests. They ran only when Xcode Cloud said it was a pull request
# (CI_PULL_REQUEST_NUMBER), so a workflow started by a branch change (the TestFlight one, and "Default copy" if
# that's how it starts) built the app without checking anything.
#
# Every time: the .xcodeproj isn't committed, so make it from project.yml, with Xcode Cloud's own build number (each
# TestFlight build needs a higher one).
set -e
cd "$CI_PRIMARY_REPOSITORY_PATH"

if [ -n "$CI_PULL_REQUEST_NUMBER" ]; then
  echo "Xcode Cloud workflow '${CI_WORKFLOW:-?}', pull request #$CI_PULL_REQUEST_NUMBER: checks and SirisKit tests"
else
  echo "Xcode Cloud workflow '${CI_WORKFLOW:-?}', branch ${CI_BRANCH:-?}: checks and SirisKit tests"
fi
scripts/check.sh
swift test --package-path Packages/SirisKit

brew install xcodegen
if [ -n "$CI_BUILD_NUMBER" ]; then
  sed -i '' "s/CURRENT_PROJECT_VERSION: \"[0-9]*\"/CURRENT_PROJECT_VERSION: \"$CI_BUILD_NUMBER\"/" project.yml
fi
xcodegen generate
