import Foundation

/// 0.10.0: SirisTrails walk photos from Apple Photos (SirisOS 12.31, GET /api/v1/trails/apple-photos).
/// The server says which recent walks want photos; the phone picks the pictures taken during each one,
/// on or near its route, and sends them one at a time. Apple Photos itself is never changed.
public struct PhotoWalks: Decodable, Sendable {
    public let walks: [PhotoWalk]
    public let near_minutes: Int
    public let near_route_m: Double
}

public struct PhotoWalk: Decodable, Sendable, Equatable {
    public let id: String
    public let name: String?
    public let start: String
    public let end: String
    /// How many more photos the walk takes.
    public let room: Int
    /// Apple ids it already has, or that were removed from it: never sent again.
    public let have: [String]
    /// The route, [lat, lon], thinned out.
    public let route: [[Double]]

    public init(id: String, name: String? = nil, start: String, end: String, room: Int, have: [String] = [], route: [[Double]] = []) {
        self.id = id; self.name = name; self.start = start; self.end = end; self.room = room; self.have = have; self.route = route
    }

    public var startDate: Date? { ISODate.parse(start) }
    public var endDate: Date? { ISODate.parse(end) }
}

/// A photo in the library, as much as picking needs.
public struct PhotoCandidate: Equatable, Sendable {
    public let id: String
    public let taken: Date
    public let lat: Double?
    public let lon: Double?

    public init(id: String, taken: Date, lat: Double? = nil, lon: Double? = nil) {
        self.id = id; self.taken = taken; self.lat = lat; self.lon = lon
    }
}

public enum TrailPhotoPicker {
    /// The window to search Apple Photos in for a walk.
    public static func window(_ walk: PhotoWalk, nearMinutes: Int) -> ClosedRange<Date>? {
        guard let start = walk.startDate, let end = walk.endDate, end >= start else { return nil }
        let pad = TimeInterval(nearMinutes * 60)
        return start.addingTimeInterval(-pad)...end.addingTimeInterval(pad)
    }

    /// The photos to send: in the window, not already had or removed, on or near the route (or with no location),
    /// oldest first, no more than the walk has room for.
    public static func pick(_ candidates: [PhotoCandidate], for walk: PhotoWalk, nearMinutes: Int, nearRouteM: Double) -> [PhotoCandidate] {
        guard walk.room > 0, let range = window(walk, nearMinutes: nearMinutes) else { return [] }
        let have = Set(walk.have)
        return candidates
            .filter { range.contains($0.taken) && !have.contains($0.id) && near($0, walk.route, within: nearRouteM) }
            .sorted { $0.taken < $1.taken }
            .prefix(walk.room)
            .map { $0 }
    }

    static func near(_ photo: PhotoCandidate, _ route: [[Double]], within metres: Double) -> Bool {
        guard let lat = photo.lat, let lon = photo.lon else { return true }
        guard !route.isEmpty else { return true }
        return route.contains { $0.count >= 2 && distance(lat, lon, $0[0], $0[1]) <= metres }
    }

    /// Great-circle distance in metres.
    public static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 6_371_000.0, rad = Double.pi / 180
        let dLat = (lat2 - lat1) * rad, dLon = (lon2 - lon1) * rad
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1 * rad) * cos(lat2 * rad) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * asin(min(1, sqrt(a)))
    }
}

/// ISO 8601 as Python writes it: with or without fractional seconds, with an offset (or taken as UTC without one).
public enum ISODate {
    public static func parse(_ text: String) -> Date? {
        var s = text
        if let dot = s.firstIndex(of: "."), let zone = s[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            s.removeSubrange(dot..<zone)
        } else if let dot = s.firstIndex(of: ".") {
            s = String(s[..<dot])
        }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        return f.date(from: s + "Z")
    }

    public static func string(_ date: Date, in zone: TimeZone = .current) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = zone
        return f.string(from: date)
    }
}

/// A multipart/form-data body (for photo uploads).
public struct MultipartForm {
    public let boundary: String
    public private(set) var body = Data()

    public init(boundary: String = "SirisOS-\(UUID().uuidString)") { self.boundary = boundary }

    public var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    public mutating func add(_ name: String, _ value: String) {
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
    }

    public mutating func add(_ name: String, file: Data, filename: String, type: String = "image/jpeg") {
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\nContent-Type: \(type)\r\n\r\n".utf8))
        body.append(file)
        body.append(Data("\r\n".utf8))
    }

    public func finished() -> Data { body + Data("--\(boundary)--\r\n".utf8) }
}

/// What the server says about a photo it was sent.
public struct UploadedPhoto: Decodable, Sendable {
    public let id: String?
    public let skipped: Bool?
}

/// One photo ready to send.
public struct WalkPhotoUpload: Sendable {
    public let walkID: String
    public let apple: String
    public let full: Data
    public let thumb: Data
    public let taken: Date
    public let lat: Double?
    public let lon: Double?
    public let width: Int?
    public let height: Int?

    public init(walkID: String, apple: String, full: Data, thumb: Data, taken: Date, lat: Double?, lon: Double?, width: Int?, height: Int?) {
        self.walkID = walkID; self.apple = apple; self.full = full; self.thumb = thumb; self.taken = taken
        self.lat = lat; self.lon = lon; self.width = width; self.height = height
    }

    public func form(boundary: String = "SirisOS-\(UUID().uuidString)", zone: TimeZone = .current) -> MultipartForm {
        var form = MultipartForm(boundary: boundary)
        form.add("photo", file: full, filename: "photo.jpg")
        form.add("thumb", file: thumb, filename: "thumb.jpg")
        form.add("taken", ISODate.string(taken, in: zone))
        form.add("apple", apple)
        if let lat, let lon { form.add("lat", String(lat)); form.add("lon", String(lon)) }
        if let width, let height { form.add("w", String(width)); form.add("h", String(height)) }
        return form
    }
}
