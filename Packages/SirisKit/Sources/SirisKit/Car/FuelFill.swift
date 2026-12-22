import Foundation

/// 0.21.0: a fill-up at the pump (SirisOS 12.66), from the Fuel widget, the app or Siri.

/// What the app needs from `GET /api/v1/car`: the last odometer reading and how much fuel the car uses.
public struct CarOverview: Decodable, Equatable, Sendable {
    public struct Odometer: Decodable, Equatable, Sendable {
        public let km: Double
        public let date: String
    }

    public struct Fuel: Decodable, Equatable, Sendable {
        public let recent_per_100: Double?
    }

    public let odometer: Odometer?
    public let fuel: Fuel?
}

/// A fill-up being typed in. The server's rules, so a slip is caught before it's sent.
public struct FillDraft: Encodable, Equatable, Sendable {
    public var date: String
    public var litres: Double?
    public var amount: Double?
    public var km: Double?
    public var full: Bool
    public var `where`: String

    public init(date: String, litres: Double? = nil, amount: Double? = nil, km: Double? = nil, full: Bool = true, where place: String = "") {
        self.date = date
        self.litres = litres
        self.amount = amount
        self.km = km
        self.full = full
        self.where = place
    }

    /// Dollars a litre, to check against the pump.
    public var price: Double? {
        guard let litres, let amount, litres > 0, amount > 0 else { return nil }
        return amount / litres
    }

    /// `last` is the odometer's newest reading, when it's known and this fill is today's.
    public func problem(last: Double? = nil) -> String? {
        guard let litres, litres > 0 else { return "How many litres?" }
        guard litres <= 300 else { return "Over 300 litres: check the pump." }
        guard let amount, amount > 0 else { return "What did it cost?" }
        guard amount <= 2000 else { return "Over $2,000: check the total." }
        if let km {
            guard km > 0, km <= 2_000_000 else { return "The odometer reading in km." }
            if let last, km < last { return "The odometer was already at \(Int(last)) km." }
        }
        return nil
    }

    /// "42.1 L for $84.20, $2.00 a litre."
    public var summary: String {
        var line = "\(Self.figure(litres ?? 0)) L for $" + String(format: "%.2f", amount ?? 0)
        if let price { line += ", $" + String(format: "%.2f", price) + " a litre" }
        return line + "."
    }

    static func figure(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.2f", value).replacingOccurrences(of: "0$", with: "", options: .regularExpression)
    }
}

extension APIClient {
    public func carOverview() async throws -> CarOverview { try await get("/api/v1/car") }

    /// Into SirisOS's car page and the tax logbook.
    public func addFill(_ fill: FillDraft) async throws {
        _ = try await request("POST", "/api/v1/car/fills", body: Self.encoder.encode(fill))
    }
}
