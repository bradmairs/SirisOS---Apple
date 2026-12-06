import Foundation

/// Any JSON, kept as it came. The workout in progress is SirisOS's web app's own shape, with fields the apps don't
/// use (hints, notes, RPE): this carries them through untouched.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case let .bool(v): try c.encode(v)
        case let .number(v):
            if v == v.rounded(), abs(v) < 1e15 { try c.encode(Int64(v)) } else { try c.encode(v) }
        case let .string(v): try c.encode(v)
        case let .array(v): try c.encode(v)
        case let .object(v): try c.encode(v)
        }
    }

    public subscript(key: String) -> JSONValue? {
        get { if case let .object(o) = self { return o[key] } else { return nil } }
        set { if case var .object(o) = self { o[key] = newValue; self = .object(o) } }
    }

    public var string: String? { if case let .string(v) = self { return v } else { return nil } }
    public var double: Double? { if case let .number(v) = self { return v } else { return nil } }
    public var int: Int? { double.map { Int($0) } }
    public var bool: Bool? { if case let .bool(v) = self { return v } else { return nil } }
    public var array: [JSONValue]? { if case let .array(v) = self { return v } else { return nil } }
    public var isNull: Bool { self == .null }

    public static func from(_ value: Double?) -> JSONValue { value.map(JSONValue.number) ?? .null }
    public static func from(_ value: Int?) -> JSONValue { value.map { .number(Double($0)) } ?? .null }
    public static func from(_ value: String?) -> JSONValue { value.map(JSONValue.string) ?? .null }

    /// Read as one of the apps' own types (say, the plan as a `GymPlan`).
    public func decoded<T: Decodable>(_ type: T.Type) -> T? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
