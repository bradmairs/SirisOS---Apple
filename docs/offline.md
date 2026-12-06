# What works without the server

SirisOS is a hub. Most of what it shows comes from the server, and from the apps and services
behind the server. The apps split into three groups.

## On the device, no server needed

- **SirisGym on the Watch:** the plan, logging, rest timer, heart rate and saving to Health. Already offline in 0.1.
- **Anything from Apple's own frameworks:** Health (steps, sleep, workouts, heart rate), the calendar (EventKit), reminders, location, the camera and documents.
- **Local data with sync later:** tasks, habits, notes, the shopping list, budgets you type in, the gym history and routines. These live in SwiftData on the device and sync with the server when it's there.
- **Simple AI on the device:** iOS's on-device model (Apple Intelligence's Foundation Models framework) can do short summaries, sorting and quick replies with no server.

## Better with the server (cached when it isn't there)

- **Daily brief:** news, weather and what needs a look.
- **SirisGym's smarts:** what to lift from your history, readiness, deloads and the coach. The Watch has the last plan sent.
- **Siris notes:** a read-only copy for search.

## Server only

- **SirisAI:** the assistant, memory, and the local model (Ollama) that runs on a home machine.
- **Home integrations:** Home Assistant, cameras, UniFi, the car, power prices, Mealie, the NAS and backups.
- **Email and the calendar sync,** the engineering tools, the Terminal, and push from server events.

## What this means for other people

A standalone **SirisGym** (with the Health parts) could work with no server at all. That's a good first
App Store product, and App Review can try it without a demo server. The full SirisOS needs a server,
either their own (self-hosted, like Home Assistant) or one we'd host. That's a later decision.
