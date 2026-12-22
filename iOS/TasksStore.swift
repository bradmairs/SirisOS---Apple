import SwiftUI
import SirisKit

/// 0.21.0: what the Tasks screen shows, and what's done to it. A tick shows at once and goes to SirisOS behind it; if
/// SirisOS says no, the list goes back to how it was, with why.
@MainActor
final class TasksStore: ObservableObject {
    struct Said: Equatable {
        let id = UUID()
        let text: String
        let undo: String?
    }

    @Published private(set) var board: TaskBoard?
    @Published private(set) var problem: String?
    @Published var said: Said?
    @Published var showWork = false
    private let api: APIClient
    /// Changes on their way: a refresh that started before one finished would bring its task back for a moment.
    private var sending = 0
    private var changes = 0

    init(api: APIClient) { self.api = api }

    func load() async {
        guard sending == 0 else { return }
        let before = changes
        do {
            let fresh = try await api.tasks(all: showWork)
            guard sending == 0, before == changes else { return }
            if fresh != board { withAnimation { board = fresh } }
            problem = nil
        } catch is CancellationError {
            return
        } catch {
            problem = error.localizedDescription
        }
    }

    func act(_ ids: Set<String>, _ action: TaskAction, until: String? = nil) async {
        guard let was = board, !ids.isEmpty else { return }
        let first = was.parts.flatMap(\.items).first { ids.contains($0.id) }?.title
        withAnimation { board = was.without(ids) }
        said = nil
        let saved = await send {
            let done = try await self.api.changeTasks(Array(ids), action, until: until)
            self.said = Said(text: action.said(done.changed, title: first), undo: done.undo)
        }
        // SirisOS couldn't be asked for the list either: put back what was there.
        if !saved, problem != nil { withAnimation { board = was } }
    }

    func undo(_ id: String) async {
        said = nil
        await send { try await self.api.undoChange(id) }
    }

    /// True once it's in the list.
    func add(_ text: String) async -> Bool {
        await send { try await self.api.addTask(text) }
    }

    /// What went wrong, or nil.
    func save(_ id: String, _ edit: TaskEdit) async -> String? {
        do {
            try await api.editTask(id, edit)
            changes += 1
            await load()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @discardableResult
    private func send(_ work: @escaping () async throws -> Void) async -> Bool {
        sending += 1
        changes += 1
        var why: String?
        do { try await work() } catch { why = error.localizedDescription }
        sending -= 1
        await load()  // what SirisOS has now: the change, or the list as it was
        if let why { said = Said(text: "Not saved: \(why)", undo: nil) }
        return why == nil
    }
}
