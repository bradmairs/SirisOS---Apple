import Foundation

/// The workout in progress, as SirisOS keeps it (12.26): one copy for the web app, the iPhone and the Watch.
///
/// `session` is the web app's own workout: every planned set is there from the start, ticked `done` as you go, with
/// warm-ups, hints and notes the Watch doesn't show. The Watch keeps only the sets you've done. `ActiveBridge`
/// turns one into the other, so a set logged on either shows on both.
public struct ActiveWorkout: Codable, Equatable, Sendable {
    public struct Ended: Codable, Equatable, Sendable {
        public var id: String?
        public var how: String?
    }

    public struct Vitals: Codable, Equatable, Sendable {
        public var hr: Double?
        public var kcal: Double?
    }

    public var session: JSONValue?
    public var plan: JSONValue?
    public var rest: JSONValue?
    public var rev: Int
    public var by: String?
    public var ended: Ended?

    public var id: String? { session?["id"]?.string }
    /// A correction to a saved workout: it stays in the browser, and is never a live workout.
    public var isEditing: Bool { session?["editing"]?.bool == true }
}

public enum ActiveEnd: String, Sendable {
    case finished, discarded
}

public extension APIClient {
    func activeWorkout() async throws -> ActiveWorkout {
        try await get("/api/v1/gym/active")
    }

    /// Put the workout back, changed from copy `base`. Throws `APIError.server(409, …)` if someone changed it first.
    @discardableResult
    func putActiveWorkout(session: JSONValue, plan: JSONValue? = nil, rest: JSONValue? = nil, base: Int?, by: String = "watch") async throws -> ActiveWorkout {
        var body: [String: JSONValue] = ["session": session, "by": .string(by), "rest": rest ?? .null]
        if let plan { body["plan"] = plan }
        if let base { body["base"] = .number(Double(base)) }
        return try Self.decoder.decode(ActiveWorkout.self, from: await request("PUT", "/api/v1/gym/active", body: Self.encoder.encode(body)))
    }

    @discardableResult
    func endActiveWorkout(id: String, how: ActiveEnd, by: String = "watch") async throws -> ActiveWorkout {
        try Self.decoder.decode(ActiveWorkout.self, from: await request("DELETE", "/api/v1/gym/active?id=\(id)&how=\(how.rawValue)&by=\(by)", body: nil))
    }

    /// Live heart rate and calories, for the pill on SirisGym's workout pages.
    func sendVitals(session: String, heartRate: Double?, energy: Double?) async throws {
        let body: [String: JSONValue] = ["session": .string(session), "hr": .from(heartRate), "kcal": .from(energy)]
        _ = try await request("PUT", "/api/v1/gym/active/vitals", body: Self.encoder.encode(body), timeout: 5)
    }

    /// Today's plan exactly as SirisOS sends it (with last time and warm-ups), to keep beside the workout.
    func gymPlanJSON(routine: String, day: Int?) async throws -> JSONValue {
        var path = "/api/v1/gym/plan?routine=\(routine.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? routine)"
        if let day { path += "&day=\(day)" }
        return try await get(path)
    }

    /// A finished workout in the web app's shape (richer than the Watch's own).
    func saveGymSession(json session: JSONValue) async throws {
        _ = try await request("POST", "/api/v1/gym/sessions", body: Self.encoder.encode(session))
    }
}

/// Between the Watch's workout and the web app's.
public enum ActiveBridge {
    // MARK: Watch → web

    /// A workout started on the Watch, as the web app would have started it: every planned set waiting to be ticked,
    /// with last time's weight and reps shown faintly, then the Watch's sets ticked.
    public static func session(from workout: Workout, plan: JSONValue?) -> JSONValue {
        let planned = plan?["exercises"]?.array ?? []
        var entries: [JSONValue] = []
        for (i, entry) in workout.entries.enumerated() {
            let ex = workout.exercises[safe: i]
            let raw = planned.first { $0["exercise"]?.string == entry.exercise }
            var sets: [JSONValue] = (raw?["warmups"]?.array ?? []).map { w in
                .object(["weight": .null, "reps": .null, "done": .bool(false), "type": .string("warmup"),
                         "hint": .object(["weight": w["weight"] ?? .null, "reps": w["reps"] ?? .null])])
            }
            let last = raw?["last"]?.array ?? []
            for n in 0..<(ex?.sets ?? 0) {
                let weight = last[safe: n]?["weight"]?.double ?? ex?.weight(forSet: n) ?? last.last?["weight"]?.double
                let reps = last[safe: n]?["reps"]?.int ?? ex?.startReps(forSet: n)
                sets.append(.object(["weight": .null, "reps": .null, "done": .bool(false), "type": .string("normal"),
                                     "hint": .object(["weight": .from(weight), "reps": .from(reps)])]))
            }
            entries.append(.object(["exercise": .string(entry.exercise), "group": .from(entry.group), "sets": .array(sets)]))
        }
        let session: JSONValue = .object([
            "id": .string(workout.id), "title": .string(workout.plan?.title ?? "Workout"),
            "started_at": .string(GymTime.stamp(workout.startedAt)),
            "routine_id": .from(workout.plan?.routine), "day": .from(workout.plan?.day), "gym": .from(workout.plan?.gym),
            "deload": plan?["deload"] ?? .bool(false), "entries": .array(entries),
        ])
        return apply(workout.entries, to: session, untick: false)
    }

    /// The Watch's sets, ticked on the web app's workout. The Watch's nth set of an exercise is the nth ticked
    /// working set there (warm-ups stay the phone's), then the next one waiting, then a new one.
    /// `untick` also clears sets the Watch no longer has (it undid one): only when the Watch itself just changed.
    public static func apply(_ watch: [EntryLog], to session: JSONValue, untick: Bool) -> JSONValue {
        var entries = session["entries"]?.array ?? []
        var used = Set<Int>()
        for entry in watch {
            guard let at = entries.indices.first(where: { !used.contains($0) && entries[$0]["exercise"]?.string == entry.exercise }) else {
                guard !entry.sets.isEmpty else { continue }
                used.insert(entries.count)
                entries.append(.object(["exercise": .string(entry.exercise), "group": .from(entry.group), "sets": .array(entry.sets.map(done))]))
                continue
            }
            used.insert(at)
            var sets = entries[at]["sets"]?.array ?? []
            let working = sets.indices.filter { sets[$0]["type"]?.string != "warmup" }
            var ticked = working.filter { sets[$0]["done"]?.bool == true }
            var waiting = working.filter { sets[$0]["done"]?.bool != true }
            for log in entry.sets.dropFirst(ticked.count) {
                if waiting.isEmpty {
                    sets.append(done(log))
                } else {
                    let i = waiting.removeFirst()
                    sets[i]["reps"] = .from(log.reps)
                    sets[i]["weight"] = .from(log.weight)
                    if let seconds = log.seconds { sets[i]["seconds"] = .number(Double(seconds)) }
                    sets[i]["done"] = .bool(true)
                    sets[i]["at"] = .from(log.at)
                }
            }
            // 0.8.0: numbers changed on the Watch for the next set go into it here, not ticked.
            if let next = entry.next, next.typed, let i = waiting.first {
                sets[i]["weight"] = .from(next.weight)
                sets[i]["reps"] = .from(next.reps)
            }
            if untick, ticked.count > entry.sets.count {
                for i in ticked.suffix(ticked.count - entry.sets.count) {
                    sets[i]["done"] = .bool(false)
                    sets[i]["at"] = .null
                }
                ticked.removeLast(ticked.count - entry.sets.count)
            }
            entries[at]["sets"] = .array(sets)
        }
        var out = session
        out["entries"] = .array(entries)
        return out
    }

    private static func done(_ log: SetLog) -> JSONValue {
        .object(["reps": .from(log.reps), "weight": .from(log.weight), "seconds": .from(log.seconds),
                 "done": .bool(true), "type": .string(log.type), "at": .from(log.at)])
    }

    /// The workout to save when it's finished: only ticked sets, no hints, as the web app's Finish sends it.
    public static func finished(_ session: JSONValue, endedAt: String) -> JSONValue {
        var out = session
        out["ended_at"] = .string(endedAt)
        out["editing"] = nil
        let entries = (session["entries"]?.array ?? []).compactMap { entry -> JSONValue? in
            let sets = (entry["sets"]?.array ?? []).filter { $0["done"]?.bool == true }.map { set -> JSONValue in
                var s = set
                s["hint"] = nil
                return s
            }
            guard !sets.isEmpty else { return nil }
            var e = entry
            e["sets"] = .array(sets)
            return e
        }
        out["entries"] = .array(entries)
        return out
    }

    /// The web app's rest timer from the Watch's, and back. The web counts in milliseconds.
    public static func rest(from workout: Workout, now: Date) -> JSONValue? {
        guard let rest = workout.rest, rest.until > now else { return nil }
        return .object(["until": .number((rest.until.timeIntervalSince1970 * 1000).rounded()),
                        "total": .number(rest.until.timeIntervalSince(now).rounded()),
                        "next": .string(rest.next), "session": .string(workout.id)])
    }

    // MARK: Web → Watch

    /// The web app's workout as the Watch shows it: each exercise in the web's order (one swapped or added on the
    /// phone appears on the Watch), with the working sets ticked so far.
    public static func workout(from active: ActiveWorkout, now: Date = Date()) -> Workout? {
        guard let session = active.session, !active.isEditing, let id = session["id"]?.string,
              let started = session["started_at"]?.string.flatMap(GymTime.date) else { return nil }
        let plan = active.plan?.decoded(GymPlan.self)
        var exercises: [PlanExercise] = []
        var entries: [EntryLog] = []
        for entry in session["entries"]?.array ?? [] {
            guard let exercise = entry["exercise"]?.string else { continue }
            let working = (entry["sets"]?.array ?? []).filter { $0["type"]?.string != "warmup" }
            let known = plan?.exercises.first { $0.exercise == exercise }
            var ex = known ?? PlanExercise(exercise: exercise, name: exercise.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").capitalized,
                                           sets: working.count, reps: "8-12", rest_s: 90, group: entry["group"]?.string)
            ex.sets = max(working.count, 1)
            if known == nil, let hint = working.first?["hint"] {
                ex.suggest = .init(weight: hint["weight"]?.double, reps: hint["reps"]?.int)
            }
            exercises.append(ex)
            // 0.8.0: the next set to do, with what's typed in it, else its faint numbers.
            let waiting = working.first { $0["done"]?.bool != true }
            let next = waiting.map { w -> NextSet in
                let typedWeight = w["weight"]?.double, typedReps = w["reps"]?.int
                return NextSet(weight: typedWeight ?? w["hint"]?["weight"]?.double, reps: typedReps ?? w["hint"]?["reps"]?.int,
                               typed: typedWeight != nil || typedReps != nil)
            }
            entries.append(EntryLog(exercise: exercise, sets: working.filter { $0["done"]?.bool == true }.map {
                SetLog(reps: $0["reps"]?.int, weight: $0["weight"]?.double, seconds: $0["seconds"]?.int,
                       type: $0["type"]?.string ?? "normal", at: $0["at"]?.string)
            }, group: entry["group"]?.string, next: next))
        }
        let watchPlan = GymPlan(routine: session["routine_id"]?.string ?? plan?.routine ?? "", day: session["day"]?.int ?? plan?.day ?? 0,
                                title: session["title"]?.string ?? plan?.title ?? "Workout", gym: session["gym"]?.string ?? plan?.gym,
                                exercises: exercises, mode_note: plan?.mode_note)
        var rest: Workout.Rest?
        if let r = active.rest, r["session"]?.string == id, let until = r["until"]?.double {
            let date = Date(timeIntervalSince1970: until / 1000)
            if date > now { rest = Workout.Rest(until: date, next: r["next"]?.string ?? "") }
        }
        return Workout(id: id, plan: watchPlan, startedAt: started, entries: entries, rest: rest)
    }

    /// Whether the Watch already shows this: the same exercises, sets and rest. If not, it's sent.
    public static func same(_ a: Workout, _ b: Workout) -> Bool {
        a.id == b.id && a.entries == b.entries
            && a.exercises.map(\.exercise) == b.exercises.map(\.exercise) && a.exercises.map(\.sets) == b.exercises.map(\.sets)
            && abs((a.rest?.until.timeIntervalSince1970 ?? 0) - (b.rest?.until.timeIntervalSince1970 ?? 0)) < 2
    }
}
