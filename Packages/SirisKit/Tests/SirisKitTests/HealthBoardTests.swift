import XCTest
@testable import SirisKit

/// 0.26.0: the app's own Health screen, from `GET /api/v1/health`. The sample is SirisOS's own, made shorter.
final class HealthBoardTests: XCTestCase {
    private let sample = #"""
    {"today": "2026-10-30", "available": true, "sources": {"sirisai": true, "health_auto_export": true, "days": 31}, "readiness": {"date": "2026-10-30", "score": 97, "band": "Primed", "advice": "A good day to push: a hard session or a long run will land well.", "early": false, "contributors": [{"key": "sleep_hours", "label": "Sleep", "unit": "h", "value": 7.9, "baseline": 7.5, "score": 100, "text": "Slept 7.9 h, enough"}, {"key": "vitals", "label": "vitals", "unit": "", "value": null, "baseline": null, "score": 100, "text": "Vitals normal"}, {"key": "load", "label": "load", "unit": "", "value": 45, "baseline": 48, "score": 100, "text": "Yesterday 45 min of exercise"}], "summary": "Yesterday 45 min of exercise", "locked": true, "locked_at": "2026-10-28T10:00"}, "sleep": {"need": 7.5, "last_night": {"date": "2026-10-30", "hours": 7.9, "deep": 1.3, "rem": 1.8, "core": 4.6, "awake": 0.4, "in_bed": null, "start": "2026-10-29 22:38:00 +1100", "end": "2026-10-30 06:41:00 +1100"}, "score": 100, "debt_7d": 0.4, "bedtime_spread_min": null, "average_7d": 7.6, "nights": [{"date": "2026-10-28", "hours": 7.7, "deep": null, "rem": null, "core": null, "awake": null, "in_bed": null, "start": null, "end": null}, {"date": "2026-10-29", "hours": 7.5, "deep": null, "rem": null, "core": null, "awake": null, "in_bed": null, "start": null, "end": null}, {"date": "2026-10-30", "hours": 7.9, "deep": 1.3, "rem": 1.8, "core": 4.6, "awake": 0.4, "in_bed": null, "start": "2026-10-29 22:38:00 +1100", "end": "2026-10-30 06:41:00 +1100"}], "debt_h": 3.2, "debt_nights": 14}, "activity": {"steps": 8432, "active_energy_kcal": 612, "exercise_minutes": 48, "stand_hours": 9, "load": {"acute_min_per_day": 47.6, "chronic_min_per_day": 47.8, "ratio": 1.0, "zone": "sweet spot"}, "exercise_series": [{"date": "2026-10-28", "value": 50}, {"date": "2026-10-29", "value": 45}, {"date": "2026-10-30", "value": 48}], "steps_series": [{"date": "2026-10-28", "value": null}, {"date": "2026-10-29", "value": null}, {"date": "2026-10-30", "value": 8432}], "workouts": [{"date": "2026-10-30", "name": "Outdoor Run", "start": "2026-10-30 06:45:00 +1100", "minutes": 45, "km": 8.2, "kcal": 600, "avg_hr": 152, "max_hr": 171}]}, "vitals": [{"key": "blood_oxygen", "label": "Blood oxygen", "unit": "%", "value": 97.0, "date": "2026-10-30", "baseline": null, "spread": null, "state": "normal", "series": [{"date": "2026-10-28", "value": null}, {"date": "2026-10-29", "value": null}, {"date": "2026-10-30", "value": 97}]}, {"key": "wrist_temperature", "label": "Wrist temperature", "unit": "°C", "value": 34.6, "date": "2026-10-30", "baseline": 34.5, "spread": 0.1, "state": "normal", "series": [{"date": "2026-10-28", "value": 34.5}, {"date": "2026-10-29", "value": 34.6}, {"date": "2026-10-30", "value": 34.6}]}, {"key": "vo2_max", "label": "VO₂ max", "unit": "ml/kg/min", "value": 47.5, "date": "2026-10-30", "baseline": null, "spread": null, "state": "normal", "series": [{"date": "2026-10-28", "value": null}, {"date": "2026-10-29", "value": null}, {"date": "2026-10-30", "value": 47.5}]}], "energy": {"now": 58, "start": 84, "wake": "06:41", "timeline": [{"time": "06:41", "value": 84}, {"time": "08:00", "value": 64}, {"time": "12:00", "value": 58}], "spent": {"awake": 9, "activity": 20, "stress": 3}, "regained": 6, "summary": "Pace yourself: keep the rest of the day steady. Training took the most today.", "estimated": false}, "trends": [{"key": "hrv_overnight", "label": "Overnight HRV", "unit": "ms", "week": 64.2, "baseline": 71.0, "change_pct": -9.6, "direction": "down", "good": false}, {"key": "sleep_hours", "label": "Sleep", "unit": "h", "week": 7.9, "baseline": 7.4, "change_pct": 6.8, "direction": "up", "good": true}, {"key": "resting_heart_rate", "label": "Resting heart rate", "unit": "bpm", "week": 54.8, "baseline": 55.1, "change_pct": -0.5, "direction": "steady", "good": null}], "strain": {"today": 8.4, "target": [10, 14], "status": "under", "advice": "Room for a session.", "max_hr": 190, "workouts": [], "week": [{"date": "2026-10-30", "strain": 8.4}]}, "weight": {"latest": 79.5, "latest_date": "2026-10-30", "trend": 79.84, "per_week": -0.2, "to_go_kg": -1.8, "series": []}, "bedtime": {"bedtime": "22:30", "wake": "06:30", "text": "Bed by 22:30"}, "readiness_history": [{"date": "2026-10-28", "score": 71}, {"date": "2026-10-29", "score": null}, {"date": "2026-10-30", "score": 97}], "getting_sick": {"date": "2026-10-30", "today": ["resting heart rate up"], "yesterday": [], "level": "early"}, "insights": [{"factor": "late", "minutes": -38, "text": "After a late meeting you sleep 38 minutes less.", "good": false}]}
    """#

    private func read(_ text: String) throws -> HealthBoard { try JSONDecoder().decode(HealthBoard.self, from: Data(text.utf8)) }

    private func cache() -> HealthCache {
        HealthCache(file: FileManager.default.temporaryDirectory.appendingPathComponent("health-\(UUID().uuidString).json"))
    }

    private func api(_ server: FakeServer) -> APIClient {
        server.on("/api/v1/devices/session", (200, #"{"access_token":"t1","expires_in":3600}"#))
        let store = MemoryCredentialStore(Credentials(server: URL(string: "https://sirisos.home")!, deviceKey: "sdk_abc", deviceID: "d1", deviceName: "iPhone"))
        return APIClient(store: store, transport: server)
    }

    func testReadsWhatSirisOSSends() throws {
        let b = try read(sample)
        XCTAssertTrue(b.available)
        XCTAssertFalse(b.guest)
        XCTAssertEqual(b.readiness?.score, 97)
        XCTAssertEqual(b.readiness?.contributors?.count, 3)
        XCTAssertEqual(b.history.map(\.score), [71, nil, 97])
        XCTAssertEqual(b.energy?.now, 58)
        XCTAssertEqual(b.strain?.target, [10, 14])
        XCTAssertEqual(b.sleep?.last?.hours, 7.9)
        XCTAssertEqual(b.sleep?.debt, 3.2)
        XCTAssertEqual(b.sleep?.nights?.count, 3)
        XCTAssertEqual(b.activity?.steps, 8432)
        XCTAssertFalse(b.vitals.isEmpty)
        XCTAssertEqual(b.weight?.perWeek, -0.2)
        XCTAssertEqual(b.trends.first?.line, "down 10%")
        XCTAssertEqual(b.insights.first?.good, false)
        XCTAssertEqual(b.unwell?.line, "Early signs you may be getting run down: resting heart rate up. An easy day and an early night help.")
        XCTAssertEqual(b.bedtime?.bedtime, "22:30")
    }

    func testAPartItDoesntKnowIsOnlyLeftOut() throws {
        let b = try read(#"{"today":"2026-12-25","available":true,"readiness":{"score":"high"},"vitals":"none","sleep":{"score":80}}"#)
        XCTAssertNil(b.readiness)
        XCTAssertEqual(b.vitals, [])
        XCTAssertEqual(b.sleep?.score, 80)
        XCTAssertNil(b.energy)
    }

    func testTheLastFiguresAreKept() async throws {
        let server = FakeServer(), cache = cache()
        defer { cache.clear() }
        let down = #"{"today":"2026-10-31","available":false,"sources":{"sirisai":false},"readiness":null}"#
        let guest = #"{"today":"2026-10-31","available":false,"guest_mode":true,"sources":{"sirisai":true}}"#
        server.on("/api/v1/health", (200, sample), (200, down), (200, guest))
        let api = api(server)
        XCTAssertNil(cache.load())
        let first = try await api.health(keeping: cache)
        XCTAssertEqual(cache.load()?.board, first)
        XCTAssertLessThan(abs(cache.load()!.at.timeIntervalSinceNow), 60)
        let second = try await api.health(keeping: cache)
        XCTAssertFalse(second.available || second.answered)
        XCTAssertEqual(cache.load()?.board, first, "SirisAI not answering doesn't lose the last ones")
        let third = try await api.health(keeping: cache)
        XCTAssertTrue(third.guest)
        XCTAssertNil(cache.load(), "guest mode does")
    }

    func testWords() {
        XCTAssertEqual(HealthWords.hours(7.4), "7h 24m")
        XCTAssertEqual(HealthWords.hours(7.999), "8h 00m")
        XCTAssertEqual(HealthWords.hours(nil), "–")
        XCTAssertEqual(HealthWords.clock("2026-10-29 22:38:00 +1100"), "10:38 pm")
        XCTAssertEqual(HealthWords.clock("00:05"), "12:05 am")
        XCTAssertNil(HealthWords.clock("late"))
        XCTAssertEqual(HealthWords.figure(71), "71")
        XCTAssertEqual(HealthWords.figure(36.46), "36.5")
    }
}
