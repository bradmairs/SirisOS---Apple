# Roadmap

## Now: for Brad, on his iPhone and Watch (TestFlight)

- [x] SirisKit: API client, pairing, SirisGym models, workout logic, outbox, tests (0.1.0)
- [x] iPhone: pairing, today's SirisGym plan, outbox, settings (0.1.0)
- [x] Watch: HealthKit workout, live heart rate, sets on the Crown, rest timer and haptic, finish to the iPhone (0.1.0)
- [x] SirisOS server: pairing codes and device keys (SirisOS 12.21.0)
- [x] Version handshake with SirisOS, the daily SirisOS check, Xcode Cloud script (0.1.0)
- [x] First build on the Mac and on Brad's iPhone (0.1.1)
- [x] The whole of SirisOS in the app: the web app in a web view, signed in by the device (0.2.0, SirisOS 12.23)
- [x] Xcode Cloud workflow to TestFlight
- [ ] Xcode Cloud "Pull requests" workflow checks every PR; no GitHub Actions (0.13.2: set up once in Xcode, see README)
- [x] iPhone: Apple Health and Fitness read natively and synced to SirisOS in the background (0.3.0, SirisOS 12.24)
- [x] iPhone: Siri and Shortcuts: send Health, open SirisGym (0.3.0)
- [ ] iPhone: more Siri and Shortcuts (App Intents): add a task, log a habit, today's brief
- [x] App icons (0.1.2)
- [ ] Watch: warm-up sets, supersets, swaps and the exercise's cues; "how many more could you have done?"
- [ ] Watch: recover a workout after the app is killed (HealthKit workout recovery)
- [ ] Watch: an empty workout (pick exercises on the Watch)
- [x] Watch: SirisOS on the watch face and in the Smart Stack, quick logging (habits, water, last night's tags) and Ask SirisAI (0.31.0, SirisOS 12.111)
- [ ] Watch: workout complications (next workout, rest left)
- [ ] iPhone: after a workout, the summary, records and how it felt
- [ ] iPhone: State of Mind (iOS 18) and workout routes to SirisTrail, from Health
- [x] iPhone: SirisGym live from the Watch (heart rate, sets, rest), SirisOS look, native notifications, Face ID lock (0.4.0, SirisOS 12.25)
- [x] One SirisGym workout on the iPhone and the Watch: start, log, finish or discard on either; live heart rate and calories on the workout pages (0.5.0, SirisOS 12.26)
- [x] Watch fixes: a working − button, a rest timer that fits, staying on screen until the end, the iPhone's starting numbers per set, a keypad for the weight (0.6.0)
- [x] No blank pull-up, swipe right for the menu, Face ID for Clarity, notifications once, the workout card expands, the Watch's effort rating (0.7.0, SirisOS 12.29)
- [x] Watch and iPhone in step with the phone locked (workout mirroring), started on either is on both, the phone follows the Watch to the next exercise, waiting numbers both ways (0.8.0, SirisOS 12.30)
- [x] Readiness from the night's HRV (`hrv_overnight` worked out on the phone), active and total calories on the Watch, the Fitness Focus how-to (0.9.0, SirisAI 4.44)
- [x] Walk photos from Apple Photos added to SirisTrail by date, time and route (0.10.0, SirisOS 12.31)
- [x] SirisGym on the Lock Screen and in the Dynamic Island: the set, its weight, the rest, and Done, − and + buttons (0.11.0)
- [x] Instant notifications through Apple's push service, with their buttons (0.12.0, SirisOS 12.32 and an APNs key)
- [x] The car logbook from the Home Screen and Siri: log a work trip, and a receipt read by SirisAI (0.13.0, SirisOS 12.33 to 12.35)
- [x] Quicker to open, and quick actions that work when they start the app (0.13.1)
- [x] Work's Now tracker on the Lock Screen and in the Dynamic Island, with Siri ("Switch task") and a quick action (0.14.0, SirisOS 12.38)
- [x] Liquid Glass on the native screens (cards, pill buttons, the live workout pill) on iOS 26, and no pinch-to-zoom (0.16.0)
- [x] SirisOS's tabs in Apple's own Liquid Glass tab bar on iOS 26, as in SETSTRA (0.17.0, redone in 0.17.1 as a real `TabView`; SirisOS 12.47)
- [x] Home Screen and Lock Screen widgets, Today and Goals, replacing the Scriptable widget (0.18.0, SirisOS 12.49)
- [x] More widgets with charts: Agenda, Sleep, Activity, Habits and SirisGym (0.19.0, SirisOS 12.50)
- [x] Six more widgets, some answered in place: Tasks, How rested, Energy, Plants, Bin night and Quick actions (0.25.0, SirisOS 12.87)
- [x] Notifications asked for once, a "Send a test" button, and the push token sent at every launch (0.20.0, SirisOS 12.55)
- [x] Health as the app's own screen, with the last figures offline; shake to undo; every old night of sleep sent (0.26.0, SirisOS 12.64's changes)
- [x] Taken out again at Brad's request: the app's own Health and Tasks screens. SirisOS's pages show instead (0.26.1)
- [x] Typed answers in notifications, every set of buttons known beforehand, and opened ones reported (0.27.1, SirisOS 12.89)
- [x] Apple Reminders as the task list, both ways (0.28.0, SirisOS 12.91)
- [x] Photos to delete stays open in Settings (0.29.1)
- [x] The Siris star on SirisAI's tab (0.29.2, SirisOS 12.104)
- [x] Receipts found in Apple Photos each night, filed by SirisOS, and their photos deleted once safely in (0.29.0, SirisOS 12.97)
- [x] A page iOS dropped in the background always comes back (0.28.1, SirisOS 12.91.2)
- [ ] Time Sensitive notifications, once the app's identifier has the capability (see 0.27.1)
- [ ] Work's timer on the Watch: what's running, with Switch, Pause and Stop through the iPhone
- [ ] iPhone: the inbox, notifications (APNs) and the daily brief
- [ ] Offline: a local copy of tasks, habits and the gym history (see [offline.md](offline.md))

## Later, only if Brad decides to sell it

- [ ] Customisable: each person's own server and integrations (Mealie, Home Assistant and so on), shown only when the server has them set up
- [ ] A standalone SirisGym that works with no server
- [ ] An App Store name (not "SirisOS": too close to Siri), privacy policy, privacy labels, a demo server for App Review
- [ ] Paid: the local AI (SirisAI with Ollama), sold through Apple's In-App Purchase (StoreKit 2)
