import XCTest
@testable import SirisKit

final class HealthExportTests: XCTestCase {
    let sydney = TimeZone(identifier: "Australia/Sydney")!
    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = sydney
        return c
    }
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testShapedLikeHealthAutoExportByTheHour() throws {
        let export = HealthExport(
            metrics: [
                .init(name: "step_count", units: "count", readings: [.qty(at(6, 9), 912), .qty(at(6, 10), 40.25)]),
                .init(name: "heart_rate", units: "count/min", readings: [.range(at(6, 9), avg: 71.4, min: 58, max: 120)]),
                .init(name: "vo2_max", units: "ml/(kg·min)", readings: []),
            ],
            sleep: [.init(start: at(5, 23, 10), end: at(6, 1, 0), stage: .core)],
            workouts: [.init(id: "w1", name: "Outdoor Run", start: at(6, 7), end: at(6, 7, 30), km: 5.01, kcal: 320,
                             heartRate: [.init(date: at(6, 7, 1), avg: 140, max: 150), .init(date: at(6, 7, 2), avg: 160, max: 171)])]
        )
        let body = try JSONSerialization.jsonObject(with: export.json(timeZone: sydney)) as! [String: Any]
        let data = body["data"] as! [String: Any]
        let metrics = data["metrics"] as! [[String: Any]]
        XCTAssertEqual(metrics.map { $0["name"] as! String }, ["step_count", "heart_rate", "sleep_analysis"])  // empty ones left out
        let steps = metrics[0]["data"] as! [[String: Any]]
        XCTAssertEqual(steps[0]["date"] as? String, "2026-12-06 09:00:00 +1100")
        XCTAssertEqual(steps[1]["qty"] as? Double, 40.25)
        let hr = (metrics[1]["data"] as! [[String: Any]])[0]
        XCTAssertEqual(hr["Avg"] as? Double, 71.4)
        XCTAssertEqual(hr["Min"] as? Double, 58)
        XCTAssertNil(hr["qty"])
        let sleep = (metrics[2]["data"] as! [[String: Any]])[0]
        XCTAssertEqual(sleep["startDate"] as? String, "2026-12-05 23:10:00 +1100")
        XCTAssertEqual(sleep["value"] as? String, "Core")
        let run = (data["workouts"] as! [[String: Any]])[0]
        XCTAssertEqual(run["name"] as? String, "Outdoor Run")
        XCTAssertEqual(run["duration"] as? Double, 1800)
        XCTAssertEqual((run["distance"] as? [String: Any])?["units"] as? String, "km")
        XCTAssertEqual((run["avgHeartRate"] as? [String: Any])?["qty"] as? Double, 150)
        XCTAssertEqual((run["maxHeartRate"] as? [String: Any])?["qty"] as? Double, 171)
        XCTAssertEqual((run["heartRateData"] as? [[String: Any]])?.count, 2)
        XCTAssertEqual(export.count, 5)
    }

    func testMinutesGoOnTheHourTheyStartedIn() {
        let readings = HealthExport.minutesByHour([(at(6, 22, 58), at(6, 23, 0)), (at(6, 22, 10), at(6, 22, 11)), (at(7, 0, 20), at(7, 0, 20))],
                                                  calendar: calendar)
        XCTAssertEqual(readings, [.qty(at(6, 22), 3), .qty(at(7, 0), 0.1)])
    }

    func testStateOfMindGoesAsHealthAutoExportsStateOfMind() throws {
        let export = HealthExport(moods: [.init(start: at(6, 20, 15), valence: -0.4321), .init(start: at(6, 21), valence: 1.5)])
        XCTAssertFalse(export.isEmpty)
        XCTAssertEqual(export.count, 2)
        let data = (try JSONSerialization.jsonObject(with: export.json(timeZone: sydney)) as! [String: Any])["data"] as! [String: Any]
        let moods = data["stateOfMind"] as! [[String: Any]]
        XCTAssertEqual(moods[0]["start"] as? String, "2026-12-06 20:15:00 +1100")
        XCTAssertEqual(moods[0]["valence"] as? Double, -0.432)
        XCTAssertEqual(moods[1]["valence"] as? Double, 1)  // kept within -1 to 1
        XCTAssertNil((try JSONSerialization.jsonObject(with: HealthExport().json()) as! [String: Any])["data"].flatMap { ($0 as? [String: Any])?["stateOfMind"] })
    }

    func testEmpty() {
        XCTAssertTrue(HealthExport(metrics: [.init(name: "step_count", units: "count", readings: [])]).isEmpty)
    }

    func testTheFirstSyncSendsAFortnightThenFromTheDayBefore() {
        let now = at(6, 15)
        let first = HealthSyncWindow.range(lastSynced: nil, now: now, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: first.start), DateComponents(month: 11, day: 23))
        XCTAssertEqual(first.end, now)
        let later = HealthSyncWindow.range(lastSynced: at(6, 9), now: now, calendar: calendar)
        XCTAssertEqual(later.start, at(5, 0))
        let long = HealthSyncWindow.range(lastSynced: at(1, 9).addingTimeInterval(-90 * 86_400), now: now, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.month, .day], from: long.start), DateComponents(month: 11, day: 6))  // at most 31 days
    }

    func testTheHistoryIsSentAgainAMonthAtATime() {
        let now = at(6, 15)
        var windows: [DateInterval] = []
        var from: Date? = nil
        while let w = HealthBackfill.next(sentFrom: from, now: now, calendar: calendar) {
            windows.append(w)
            from = w.start
        }
        XCTAssertEqual(windows.first?.end, at(6, 0), "up to today, which the usual sync sends")
        XCTAssertEqual(windows.count, 4, "120 days, 31 at a time")
        XCTAssertTrue(windows.allSatisfy { $0.duration <= Double(HealthSyncWindow.mostDays) * 86_400 + 3600 })
        let oldest = calendar.date(byAdding: .day, value: -119, to: at(6, 0))!
        XCTAssertEqual(windows.last?.start, oldest)
        XCTAssertEqual(zip(windows, windows.dropFirst()).filter { $0.start != $1.end }.count, 0, "no gaps")
    }

    func testOldNightsGoBackToTheFirstOneAMonthAtATime() {
        let now = at(6, 15)
        let first = calendar.date(from: DateComponents(year: 2024, month: 3, day: 9, hour: 6, minute: 40))!
        var windows: [DateInterval] = []
        var from: Date? = nil
        while let w = OldNights.next(sentFrom: from, firstNight: first, now: now, calendar: calendar) {
            windows.append(w)
            from = w.start
            XCTAssertLessThan(windows.count, 100)
        }
        XCTAssertEqual(windows.first?.end, at(6, 0))
        XCTAssertEqual(windows.last?.start, calendar.startOfDay(for: first), "the first night's morning is in")
        XCTAssertEqual(windows.count, 33)
        XCTAssertEqual(zip(windows, windows.dropFirst()).filter { $0.start != $1.end }.count, 0, "no gaps")
        XCTAssertNil(OldNights.next(sentFrom: nil, firstNight: at(6, 6), now: now, calendar: calendar), "only last night: the usual sync has it")
    }

    func testANapTheAfternoonBeforeIsLeftOutButTheNightIsWhole() {
        let night: [HealthExport.SleepSegment] = [
            .init(start: at(5, 22, 30), end: at(5, 22, 45), stage: .inBed),
            .init(start: at(5, 22, 45), end: at(6, 1, 0), stage: .core),
            .init(start: at(6, 2, 0), end: at(6, 6, 30), stage: .deep),
        ]
        let nap = HealthExport.SleepSegment(start: at(5, 14, 0), end: at(5, 15, 0), stage: .core)
        let todaysNap = HealthExport.SleepSegment(start: at(6, 14, 0), end: at(6, 14, 30), stage: .core)
        XCTAssertEqual(HealthExport.nights([nap] + night + [todaysNap], from: at(6, 0)), night + [todaysNap])
        XCTAssertEqual(HealthExport.nights([nap], from: at(6, 0)), [])
        XCTAssertEqual(HealthExport.nights([], from: at(6, 0)), [])
        // Broken off before midnight and back to sleep within two hours: still the one night.
        let early = HealthExport.SleepSegment(start: at(5, 21, 0), end: at(5, 23, 30), stage: .core)
        let later = HealthExport.SleepSegment(start: at(6, 1, 0), end: at(6, 6, 0), stage: .core)
        XCTAssertEqual(HealthExport.nights([early, later], from: at(6, 0)), [early, later])
        // The day before's window leaves that night to this one, rather than sending its first hours.
        XCTAssertEqual(HealthExport.nights([nap] + night, from: at(5, 0), until: at(6, 0)), [nap])
    }

    func testTheHistoryWaitsForAServerThatKeepsWakeUps() {
        func result(_ days: [String: [String: Double]]?) -> HealthImportResult { .init(ok: true, days: days, ignored: nil) }
        XCTAssertFalse(HealthBackfill.serverIsReady(result(nil)))
        XCTAssertFalse(HealthBackfill.serverIsReady(result(["2026-12-05": ["sleep_hours": 7.2, "sleep_awake_h": 0.4]])), "an older SirisAI")
        XCTAssertTrue(HealthBackfill.serverIsReady(result(["2026-12-05": ["steps": 900], "2026-12-06": ["sleep_wakeups": 0]])), "slept through counts")
    }

    func testSendsWithTheDeviceSession() async throws {
        let server = FakeServer()
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600,"username":"brad"}"#))
        server.on("/api/v1/health/import/app", (200, #"{"ok":true,"format":"health_auto_export","days":{"2026-12-05":{"steps":9000},"2026-12-06":{"steps":912}}}"#))
        let store = MemoryCredentialStore()
        try store.save(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "k", deviceID: "d", deviceName: "iPhone"))
        let api = APIClient(store: store, transport: server, appVersion: "0.3.0")
        let result = try await api.importHealth(HealthExport(metrics: [.init(name: "step_count", units: "count", readings: [.qty(at(6, 9), 912)])]),
                                                timeZone: sydney)
        XCTAssertEqual(result.summary, "2 days (2026-12-05 to 2026-12-06)")
        XCTAssertFalse(HealthBackfill.serverIsReady(result), "nothing about wake-ups in the reply")
        server.on("/api/v1/health/import/app", (200, #"{"ok":true,"days":{"2026-12-06":{"sleep_hours":7.1,"sleep_wakeups":2.0,"sleep_awake_longest_h":0.25}}}"#))
        let newer = try await api.importHealth(HealthExport(metrics: [.init(name: "step_count", units: "count", readings: [.qty(at(6, 9), 912)])]),
                                               timeZone: sydney)
        XCTAssertTrue(HealthBackfill.serverIsReady(newer))
        let sent = server.seen.last!
        XCTAssertEqual(sent.url?.path, "/api/v1/health/import/app")
        XCTAssertEqual(sent.value(forHTTPHeaderField: "Authorization"), "Bearer t1")
        XCTAssertEqual(sent.timeoutInterval, 120)
    }
}

final class OvernightHRVTests: XCTestCase {
    let sydney = TimeZone(identifier: "Australia/Sydney")!
    var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = sydney
        return c
    }
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    func testOnlyTheReadingsTakenAsleepCountForTheDayYouWokeUp() {
        let sleep: [HealthExport.SleepSegment] = [
            .init(start: at(5, 22, 30), end: at(5, 22, 50), stage: .inBed),  // in bed, not asleep yet
            .init(start: at(5, 22, 50), end: at(6, 2, 0), stage: .core),
            .init(start: at(6, 2, 0), end: at(6, 2, 10), stage: .awake),
            .init(start: at(6, 2, 10), end: at(6, 6, 30), stage: .deep),
            .init(start: at(6, 14, 0), end: at(6, 14, 40), stage: .core),  // a nap: shorter, so the night stands
        ]
        let hrv: [(date: Date, ms: Double)] = [
            (at(5, 22, 40), 20),  // before falling asleep
            (at(5, 23, 30), 60),
            (at(6, 2, 5), 25),    // awake in the night
            (at(6, 4, 0), 80),
            (at(6, 6, 45), 30),   // after waking
            (at(6, 14, 20), 90),  // the nap
        ]
        let nights = OvernightHRV.nights(hrv: hrv, sleep: sleep, calendar: calendar)
        XCTAssertEqual(nights, [.qty(at(6, 0), 70)])
    }

    func testANightWithNoReadingsAsleepIsLeftOut() {
        let sleep: [HealthExport.SleepSegment] = [.init(start: at(5, 23), end: at(6, 7), stage: .core)]
        XCTAssertEqual(OvernightHRV.nights(hrv: [(at(6, 8), 40)], sleep: sleep, calendar: calendar), [])
    }
}
