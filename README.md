# SirisOS for iPhone and Apple Watch

The native SirisOS apps: an iPhone app and **SETSTRA** (SirisGym in the code) on the Apple Watch. They talk to the
SirisOS server you already run (`bradmairs/SirisOS`). They're built for Brad first, on his iPhone and Watch through TestFlight. Selling them comes later, if
all goes well (see [docs/roadmap.md](docs/roadmap.md)).

**Version 0.1.0** ([release notes](docs/releases/0.1.0.md)).

## How it fits together

```text
 Apple Watch: SirisGym ──WatchConnectivity──► iPhone: SirisOS ──HTTPS──► SirisOS server (/api)
   HealthKit workout, live heart rate         pairing, outbox,             gym plan, sessions
   sets and rest timer, works offline         today's plan to the Watch    (SirisOS 12.21+)
```

- **Packages/SirisKit**: the shared Swift package. It has the API client, pairing, SirisGym's models, the workout logic and the outbox. It's unit tested with `swift test`.
- **iOS/**: the iPhone app. Its screens are pairing, today's SirisGym plan and Settings.
- **Watch/**: the Watch app. 0.31.0: SirisOS's home screen, habits, water, last night's tags and Ask SirisAI (`WristViews.swift`, `WristModel.swift`), with the SirisGym workout under Workout. It starts a HealthKit strength workout, logs sets (weight on the Digital Crown), runs the rest timer with a haptic, and sends the finished workout to the iPhone.
- **WatchFace/**: SirisOS on the watch face (0.31.0). It draws what the Watch app last kept in their shared Keychain group.

The **Watch never talks to the server**. The iPhone sends it today's plan, and the Watch hands back
the finished workout. So the Watch needs no key, and a workout logged with no signal is never lost:
- The system queues it until the iPhone is near.
- The iPhone keeps it in its outbox until SirisOS answers.
- SirisOS replaces a workout sent twice, so retrying never counts it twice.

**One workout on both (0.5.0, SirisOS 12.26).** SirisOS keeps the SirisGym workout in progress, and the web app in
the iPhone app reads and writes it there. The iPhone passes the Watch's side through (`iOS/GymSync.swift`): a
workout started on either starts on both, a set logged on either shows on both, and finishing or discarding on
either ends both. Live heart rate and calories from the Watch show on the workout pages.

## Sign-in: pairing

A native app can't use the web app's passkey on a private home server name, because Apple has to
check the server's domain first. So each iPhone is **paired once** (SirisOS 12.21):

1. In SirisOS, open **Security → iPhone and Watch apps → Pair a device**. You get a code like `ABCD-EFGH` (ten minutes, works once).
2. In the app, enter the server address (as you open it in Safari) and the code.

The app keeps its device key in the Keychain and trades it for a one-hour session when it needs
one. Unpairing the device in SirisOS signs it out at once.

## Building it (on the Mac)

One-time setup:
1. Install Xcode from the Mac App Store.
2. Run `brew install xcodegen`.
3. Join the Apple Developer Program to install on the iPhone and Watch, and for HealthKit.

Then:

```bash
git clone https://github.com/bradmairs/SirisOS---Apple && cd SirisOS---Apple
xcodegen                      # makes SirisOS.xcodeproj from project.yml
open SirisOS.xcodeproj
```

1. In Xcode, select the **SirisOS** target → Signing & Capabilities and pick your team. Do the same for **SirisGymWatch**. Or put your Team ID in `DEVELOPMENT_TEAM` in `project.yml` once.
2. Choose your iPhone as the destination and press Run. The Watch app installs with it; on the Watch, open the Watch app's settings if it doesn't appear.
3. The first time, iOS asks you to trust the developer: Settings → General → VPN & Device Management.

Run `xcodegen` again after pulling changes that add files. The `.xcodeproj` isn't committed.

## Shipping: TestFlight through Xcode Cloud (one-time setup)

Once this is set up, every merge to `main` builds both apps and sends them to TestFlight, and your iPhone updates
the app just as `make update` updates the server.

1. **In App Store Connect** (appstoreconnect.apple.com → Apps → +), add a new app:
   - bundle ID `com.bradmairs.sirisos`; Xcode can register it the first time you run on your phone;
   - the name can be anything for now, since it's never shown publicly.
2. **In Xcode**, with the project open: Product → Xcode Cloud → Create Workflow, and pick the SirisOS app.
   - Let it connect to GitHub, and grant it this repo.
   - **Start condition:** changes to the `main` branch.
   - **Action:** Archive the `SirisOS` scheme, for iOS.
   - **Post-action:** TestFlight (Internal Testing), to a group with you in it.
3. Install TestFlight on your iPhone, accept the invite, and turn on automatic updates.

Xcode Cloud runs `ci_scripts/ci_post_clone.sh`, which makes the project from `project.yml` and uses Xcode Cloud's build
number. The developer program includes 25 hours of Xcode Cloud a month, which is plenty for this.

### Checking pull requests in Xcode Cloud (0.13.2, as in SETSTRA)

This repo uses no GitHub Actions. Pull requests are checked by a second Xcode Cloud workflow, set up once:

1. **In Xcode:** Integrate → Manage Workflows → +, named **Pull requests**.
2. **Start condition:** Pull Request Changes, from any branch, into `main`. Remove any other start condition.
3. **Actions:** Build the `SirisOS` scheme for iOS (this builds the Watch app inside it). Add **Test** only if you want
   the simulator tests too (SirisKit's run anyway).
4. **No post-actions** (nothing goes to TestFlight from a pull request).

`ci_post_clone.sh` runs `scripts/check.sh` and SirisKit's tests before every Xcode Cloud build (0.14.1: pull requests
and merges alike, so the TestFlight build is checked too, whatever starts the workflow). A failure fails the build, and the pull request's check on GitHub goes red. Releases are tagged from
the Mac with `scripts/release.sh` after a version is merged.

## Staying in step with SirisOS

- **Versions:** the app tells the server its version, and the server answers with its own (SirisOS 12.22). If either is behind, the app says which to update; SirisOS → Security shows each device's app version.
- **The contract:** SirisOS's `test_apple_contract.py` stops any session from breaking the routes the app uses.
- **New server features:** they go on SirisOS's "For the app" list (`docs/apple-app.md`). `scripts/server-check.sh` says whether SirisOS has moved on since `SERVER_VERSION` (what the app last caught up with), and what's waiting on that list.

**Tests:** `swift test --package-path Packages/SirisKit`, and `scripts/check.sh` for the quick checks. Xcode Cloud's
workflows run both before every build, and build the iPhone and Watch apps.

## Working on it

See [CLAUDE.md](CLAUDE.md) for the rules (version with every PR, merge when Xcode Cloud's check is green) and
[docs/roadmap.md](docs/roadmap.md) for what's next.
