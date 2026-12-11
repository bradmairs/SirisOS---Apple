import Foundation

/// 0.13.0: the car logbook (SirisOS 12.33 and 12.34), from the iPhone: a work trip logged from the Home Screen, and a
/// fuel docket or receipt photo read by SirisAI into an expense.

/// Days as the logbook writes them ("2026-12-10"), and shortly for people ("10 Dec").
public enum CarDay {
    public static func string(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    public static func short(_ text: String) -> String? {
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]) else { return nil }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(parts[2]) \(months[parts[1] - 1])"
    }
}

/// What the app needs from `GET /api/v1/tax/car` to start a trip: the last odometer reading and the usual trip.
public struct CarStart: Decodable, Sendable, Equatable {
    public struct Defaults: Decodable, Sendable, Equatable {
        public let destination: String?
        public let purpose: String?
    }

    public let latest_km: Double?
    public let defaults: Defaults?

    public init(latest_km: Double?, defaults: Defaults?) {
        self.latest_km = latest_km
        self.defaults = defaults
    }
}

/// A work trip being filled in. The same rules as the server's, so a mistake is caught before it's sent.
public struct TripDraft: Encodable, Sendable, Equatable {
    public var date: String
    public var start_km: Double?
    public var end_km: Double?
    public var destination: String
    public var purpose: String

    public init(date: String, start_km: Double? = nil, end_km: Double? = nil, destination: String = "", purpose: String = "") {
        self.date = date
        self.start_km = start_km
        self.end_km = end_km
        self.destination = destination
        self.purpose = purpose
    }

    /// Today's trip, starting where the last one ended, to the usual place for the usual reason.
    public static func from(_ start: CarStart, on day: Date, calendar: Calendar = .current) -> TripDraft {
        TripDraft(date: CarDay.string(day, calendar: calendar), start_km: start.latest_km,
                  destination: start.defaults?.destination ?? "", purpose: start.defaults?.purpose ?? "")
    }

    /// The km driven, once both readings make sense.
    public var km: Double? {
        guard let start = start_km, let end = end_km, end > start else { return nil }
        return ((end - start) * 10).rounded() / 10
    }

    /// What's wrong, in the server's words, or nil when it can be sent.
    public var problem: String? {
        guard let start = start_km, let end = end_km else { return "Both odometer readings, start and end." }
        guard start >= 0, end >= 0, start < 3_000_000, end < 3_000_000 else { return "The odometer readings in km." }
        guard end > start else { return "The end reading has to be more than the start." }
        guard end - start <= 3000 else { return "Over 3,000 km in one trip: check the readings." }
        return nil
    }
}

/// A trip the server saved.
public struct SavedTrip: Decodable, Sendable, Equatable {
    public let id: String
    public let date: String
    public let km: Double
    public let destination: String?
}

/// A receipt SirisAI read (`POST /api/v1/tax/car/expenses/read`): the expense it added, marked to check.
public struct ReadReceipt: Decodable, Sendable {
    public struct Expense: Decodable, Sendable {
        public let id: String?
        public let date: String?
        public let vendor: String?
        public let kind: String?
        public let amount: Double?
    }

    public let expense: Expense
    public let same_as: JSONValue?

    /// One line for a notification or a dialog: "Ampol, 10 Dec: $84.20 (fuel). Check it in the car logbook."
    public var summary: String {
        var line = expense.vendor ?? "The receipt"
        if let day = expense.date, let pretty = CarDay.short(day) { line += ", \(pretty)" }
        if let amount = expense.amount { line += ": $" + String(format: "%.2f", amount) } else { line += ": no total found" }
        if let kind = expense.kind, kind != "other" { line += " (\(kind))" }
        line += "."
        if let twin = same_as, twin != .null { line += " It may be one you already have." }
        return line + " Check it in the car logbook."
    }
}

/// A receipt to send: a photo (JPEG) or a PDF.
public struct ReceiptUpload: Sendable {
    public let data: Data
    public let filename: String
    public let type: String

    public init(data: Data, filename: String, type: String) {
        self.data = data
        self.filename = filename
        self.type = type
    }

    public static let maxBytes = 20 * 1024 * 1024

    public func form(boundary: String = "SirisOS-\(UUID().uuidString)") -> MultipartForm {
        var form = MultipartForm(boundary: boundary)
        form.add("file", file: data, filename: filename, type: type)
        return form
    }
}

extension APIClient {
    /// 0.13.0: where the next trip starts.
    public func carStart() async throws -> CarStart {
        try await get("/api/v1/tax/car")
    }

    /// 0.13.0: a work trip to the logbook.
    public func addCarTrip(_ trip: TripDraft) async throws -> SavedTrip {
        try await post("/api/v1/tax/car/trips", trip)
    }

    /// 0.13.0: a receipt for SirisAI to read into a car expense. It can take a while: SirisAI reads it first.
    public func readCarReceipt(_ upload: ReceiptUpload) async throws -> ReadReceipt {
        let form = upload.form()
        let data = try await request("POST", "/api/v1/tax/car/expenses/read", body: form.finished(), timeout: 300,
                                     contentType: form.contentType)
        return try Self.decoder.decode(ReadReceipt.self, from: data)
    }
}
