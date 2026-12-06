import Foundation

/// SirisGym's routes on SirisOS.
public extension APIClient {
    func gymOverview() async throws -> GymOverview {
        try await get("/api/v1/gym")
    }

    /// Today's plan for a routine: the next day in turn unless `day` is given.
    func gymPlan(routine: String, day: Int? = nil) async throws -> GymPlan {
        var path = "/api/v1/gym/plan?routine=\(routine.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? routine)"
        if let day { path += "&day=\(day)" }
        return try await get(path)
    }

    @discardableResult
    func saveGymSession(_ session: GymSession) async throws -> SavedSession {
        try await post("/api/v1/gym/sessions", session)
    }
}
