import Foundation

/// Finished workouts waiting to reach SirisOS (the gym has no signal, the server's down).
///
/// Kept as a file, so a workout survives the app closing. Each is sent with its own id, and
/// SirisOS replaces a session sent twice, so retrying is always safe.
public actor Outbox {
    private let file: URL
    private var items: [GymSession]

    public init(file: URL) {
        self.file = file
        self.items = (try? JSONDecoder().decode([GymSession].self, from: Data(contentsOf: file))) ?? []
    }

    public static func standard() -> Outbox {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return Outbox(file: dir.appendingPathComponent("gym-outbox.json"))
    }

    public var pending: [GymSession] { items }

    /// Queue a workout. One already waiting with the same id is replaced where it stands, so the queue stays oldest first.
    public func add(_ session: GymSession) {
        if let i = items.firstIndex(where: { $0.id == session.id }) {
            items[i] = session
        } else {
            items.append(session)
        }
        persist()
    }

    /// Send what's waiting, oldest first. Returns how many went; stops at the first failure.
    @discardableResult
    public func flush(using send: (GymSession) async throws -> Void) async -> Int {
        var sent = 0
        while let next = items.first {
            do {
                try await send(next)
            } catch {
                break
            }
            items.removeFirst()
            persist()
            sent += 1
        }
        return sent
    }

    private func persist() {
        try? JSONEncoder().encode(items).write(to: file, options: .atomic)
    }
}
