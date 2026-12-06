#!/bin/sh
# Xcode Cloud runs this after cloning. The .xcodeproj isn't committed, so make it from project.yml,
# with Xcode Cloud's own build number (each TestFlight build needs a higher one).
set -e
cd "$CI_PRIMARY_REPOSITORY_PATH"
brew install xcodegen
if [ -n "$CI_BUILD_NUMBER" ]; then
  sed -i '' "s/CURRENT_PROJECT_VERSION: \"[0-9]*\"/CURRENT_PROJECT_VERSION: \"$CI_BUILD_NUMBER\"/" project.yml
fi
xcodegen generate
