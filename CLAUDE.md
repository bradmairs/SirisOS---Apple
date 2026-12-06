# Working on SirisOS Apple

The iPhone and Apple Watch apps for SirisOS. Read [README.md](README.md) and [docs/roadmap.md](docs/roadmap.md) first.
The server is `bradmairs/SirisOS`. Every route the apps use is in its `docs/api.md`, and a change the apps need on the
server goes there as its own PR, with its own version.

## Versions and shipping (Brad's rules, as in SirisOS)

- **Bump the version in every pull request:** `scripts/bump-version.sh fix|feature|section` (Section.Feature.Fix).
  It updates `VERSION`, `MARKETING_VERSION` and the build number in `project.yml`, and starts
  `docs/releases/<version>.md` for you to fill in.
- **Merge automatically:** open the PR, wait for CI to go green, mark it ready and squash-merge it without asking. Never merge red.
- Merging a `VERSION` change tags `v<version>` and publishes a GitHub release (`.github/workflows/release.yml`).

## Building

- Cloud sessions run on Linux, with no Swift or Xcode. CI (macOS) is the compiler there: push, then read the failed
  step's log with `gh api`. On Brad's Mac: `xcodegen` then build in Xcode, or `swift test --package-path Packages/SirisKit`.
- Keep logic in `Packages/SirisKit` (tested) and the app targets thin (SwiftUI, HealthKit, WatchConnectivity).
- Swift 5 language mode, iOS 17 and watchOS 10.
- `project.yml` is the project. Never commit an `.xcodeproj`.

## Product rules

- **Nothing Brad-specific in the app.** The server, names and integrations come from the server or from pairing, so
  other people can use it later.
- **The Watch never talks to the server.** It goes through the iPhone (see README).
- **Never write secrets in code or docs.** The device key stays in the Keychain.

## Siris: record what you build (Brad's standing instruction)

When a session here builds, changes, deploys or retires a feature, record it in Siris (`bradmairs/Siris-Second-Brain`)
before finishing: follow `plugins/siris-brain/skills/learn/SKILL.md` there, write through `tools/brain.py learn` to the
note **"SirisOS Apple"**, commit and push. End the reply with `🧠 Siris learned: [[SirisOS Apple]] (updated)`.
