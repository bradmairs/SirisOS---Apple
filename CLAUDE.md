# Working on SirisOS Apple

The iPhone and Apple Watch apps for SirisOS. Read [README.md](README.md) and [docs/roadmap.md](docs/roadmap.md) first.
The server is `bradmairs/SirisOS`. Every route the apps use is in its `docs/api.md`, and a change the apps need on the
server goes there as its own PR, with its own version.

## Keeping the app and SirisOS in step (Brad's rule since 2026-12-06)

Brad wants every improvement on both the server and the app, whichever session makes it (this one, SirisOS - Local
or SirisOS - Cloud). At the start of each session here:

1. Run `scripts/server-check.sh`: it compares SirisOS's `VERSION` with `SERVER_VERSION` here and lists what's waiting
   on SirisOS's "For the app" list (`docs/apple-app.md`). Skim the release notes in between. (A daily GitHub Action
   did this until 0.13, opening a `sirisos-sync` issue; close any still open.)
2. Bring what applies to the app. Tick its line in `docs/apple-app.md` in SirisOS with the app version, and set
   `SERVER_VERSION` here.
3. If the app needs something new on the server, build it in SirisOS first, as its own PR, version and contract test
   (`apps/backend/tests/test_apple_contract.py`), merge it, then the app PR. Raise `Compatibility.minimumServer` when
   the app starts relying on it. Each side tells the other its version, so a phone or server that's behind is told to
   update.
4. Both ship by themselves once merged: the server with `make update` (or Update now in SirisOS) on each PC that runs
   it, and the app through Xcode Cloud to TestFlight.

## Versions and shipping (Brad's rules, as in SirisOS)

- **Bump the version in every pull request:** `scripts/bump-version.sh fix|feature|section` (Section.Feature.Fix).
  It updates `VERSION`, `MARKETING_VERSION` and the build number in `project.yml`, and starts
  `docs/releases/<version>.md` for you to fill in.
- **Merge automatically:** run `scripts/check.sh`, push, open the PR, wait for Xcode Cloud's "Pull requests" check to
  go green, mark it ready and squash-merge it without asking. **Never merge red, or unchecked.** If it fails, read the
  check run's output with `gh api repos/bradmairs/SirisOS---Apple/commits/<sha>/check-runs`, fix it and push again
  (ask Brad for the build log in Xcode if that isn't enough).
- **No GitHub Actions** (Brad's decision, 2026-12-13, as in SETSTRA). Don't add workflows to `.github/`.
- **After merging a `VERSION` change, tag and release it** with `scripts/release.sh` (`v<version>` on main, notes from
  the release notes). Cloud sessions can't create tags or releases, so tell Brad to run it on his Mac
  (`git pull && scripts/release.sh`).
- Merging to main also starts Xcode Cloud, which builds the app and sends it to TestFlight (`ci_scripts/ci_post_clone.sh`
  makes the project and sets the build number).

## Building

- Cloud sessions run on Linux, with no Swift or Xcode. **Xcode Cloud is the compiler** there. Its "Pull requests"
  workflow runs `scripts/check.sh` and SirisKit's tests (`ci_scripts/ci_post_clone.sh`), then builds the iPhone and
  Watch apps, and reports to the PR as a check. Run `scripts/check.sh` before pushing.
  On Brad's Mac: `xcodegen` then build in Xcode, or `swift test --package-path Packages/SirisKit`.
- Keep logic in `Packages/SirisKit` (tested) and the app targets thin (SwiftUI, HealthKit, WatchConnectivity).
- Swift 5 language mode, iOS 17 and watchOS 10.
- `project.yml` is the project. Never commit an `.xcodeproj`.

## Product rules

- **Brad first (his rule since 2026-12-06).** The app is for Brad and his iPhone and Watch. Build what works best for
  him and his SirisOS. Selling it to other people comes later, only if all goes well, so don't spend effort on
  generalising, accounts, App Store review or paid features until he asks. Cheap habits that keep that door open
  are fine: the server address and names come from pairing, not from code.
- **The Watch never talks to the server.** It goes through the iPhone (see README).
- **Never write secrets in code or docs.** The device key stays in the Keychain.

## Siris: record what you build (Brad's standing instruction)

When a session here builds, changes, deploys or retires a feature, record it in Siris (`bradmairs/Siris-Second-Brain`)
before finishing: follow `plugins/siris-brain/skills/learn/SKILL.md` there, write through `tools/brain.py learn` to the
note **"SirisOS Apple"**, commit and push. End the reply with `🧠 Siris learned: [[SirisOS Apple]] (updated)`.
