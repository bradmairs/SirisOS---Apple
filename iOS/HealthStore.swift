import SwiftUI
import SirisKit

/// 0.26.0: what the Health screen shows. It opens on the last figures and gets new ones behind them; with no connection the
/// last ones stay, with when they're from.
@MainActor
final class HealthStore: ObservableObject {
    @Published private(set) var board: HealthBoard?
    @Published private(set) var at: Date?
    @Published private(set) var problem: String?
    private let api: APIClient
    private let cache: HealthCache
    private var loading = false

    init(api: APIClient, cache: HealthCache = .standard()) {
        self.api = api
        self.cache = cache
        last()
    }

    /// Whether there are figures to show without asking SirisOS.
    var hasFigures: Bool { board?.available == true }

    private func last() {
        guard board == nil, let kept = cache.load() else { return }
        board = kept.board
        at = kept.at
    }

    func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        last()  // made while the phone was locked, the file couldn't be read then
        do {
            let fresh = try await api.health(keeping: cache)
            if !fresh.available, !fresh.guest, hasFigures {
                problem = fresh.answered ? "SirisOS has no health data just now." : "SirisAI isn't answering."
                return
            }
            if fresh != board { withAnimation { board = fresh } }
            at = Date()
            problem = nil
        } catch is CancellationError {
            return
        } catch {
            problem = error.localizedDescription
        }
    }

    /// The iPhone was unpaired.
    func forget() {
        cache.clear()
        board = nil
        at = nil
        problem = nil
    }
}
