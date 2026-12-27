import Foundation

/// 0.29.0: receipts from Apple Photos (SirisOS 12.97, /api/v1/photo-receipts).
/// The phone picks out recent photos that read like a receipt and sends them; SirisOS files each one, and says which
/// photos may then be deleted, having checked just then that the entry and the picture are both safely there.
public struct PhotoReceiptsState: Decodable, Sendable, Equatable {
    /// False when the job is turned off on SirisOS's Jobs page.
    public let on: Bool
    /// How many days back to look.
    public let days: Int
    /// Every photo SirisOS has had already, whatever it made of it: never sent again.
    public let have: [String]
    /// The ones that may be deleted from Photos.
    public let ready: [ReadyPhoto]
    /// Filed and not known to be deleted yet (`ready` or not).
    public let filed: [String]
    /// Still being read.
    public let waiting: Int
}

public struct ReadyPhoto: Decodable, Sendable, Equatable, Identifiable {
    public let id: String
    public let apple: String
    public let shop: String
    public let total: Double
    public let bought: String
    /// "Car logbook", "Receipts and Things", "Already in Car logbook".
    public let place: String

    public init(id: String, apple: String, shop: String, total: Double, bought: String, place: String) {
        self.id = id; self.apple = apple; self.shop = shop; self.total = total; self.bought = bought; self.place = place
    }

    public var title: String { "\(shop), $\(String(format: "%.2f", total))" }
}

/// A photo in the library, as much as choosing needs.
public struct ReceiptCandidate: Sendable, Equatable {
    public let id: String
    public let taken: Date
    public let screenshot: Bool
    public let favourite: Bool
    public let deletable: Bool

    public init(id: String, taken: Date, screenshot: Bool = false, favourite: Bool = false, deletable: Bool = true) {
        self.id = id; self.taken = taken; self.screenshot = screenshot; self.favourite = favourite; self.deletable = deletable
    }
}

public enum ReceiptPicker {
    /// The photos to read on the phone, newest first: recent, not had or looked at before, and not a screenshot, a
    /// favourite (you want to keep it) or one the phone couldn't delete anyway.
    public static func toLookAt(_ photos: [ReceiptCandidate], state: PhotoReceiptsState, looked: Set<String>, now: Date) -> [ReceiptCandidate] {
        let since = now.addingTimeInterval(-Double(state.days) * 86_400)
        let have = Set(state.have)
        return photos
            .filter { $0.taken >= since && $0.deletable && !$0.screenshot && !$0.favourite && !have.contains($0.id) && !looked.contains($0.id) }
            .sorted { $0.taken > $1.taken }
    }

    /// Does the writing in a photo read like a receipt? An amount in dollars and cents, and at least two of the words
    /// receipts have. Only decides what's sent to SirisOS: SirisAI decides whether it is one.
    public static func looksLikeReceipt(_ lines: [String]) -> Bool {
        let text = " " + lines.joined(separator: " \n ").lowercased() + " "
        guard text.range(of: #"\d+\s?[.,]\s?\d{2}(?!\d)"#, options: .regularExpression) != nil else { return false }
        let found = words.filter { text.range(of: "(?<![a-z])\($0)(?![a-z])", options: .regularExpression) != nil }
        return found.count >= 2
    }

    static let words = ["tax invoice", "invoice", "receipt", "docket", "abn", "a\\.b\\.n", "gst", "sub ?total", "total", "amount", "paid", "balance", "change",
                        "eftpos", "visa", "mastercard", "debit", "credit", "approved", "cash", "qty", "unleaded", "diesel", "litres?", "pump", "items?"]

    /// The photos SirisOS filed that are no longer in the library.
    public static func gone(filed: [String], inLibrary: Set<String>) -> [String] {
        filed.filter { !inLibrary.contains($0) }
    }

    /// What the album for the Shortcut must change to hold exactly the photos that may go.
    public static func album(now: [String], ready: [String]) -> (add: [String], remove: [String]) {
        let have = Set(now), want = Set(ready)
        return (ready.filter { !have.contains($0) }, now.filter { !want.contains($0) })
    }

    /// The next 1 am: when to ask iOS for time from.
    public static func nextNight(after now: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: now, matching: DateComponents(hour: 1, minute: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(86_400)
    }
}

public struct ReceiptPhotoUpload: Sendable {
    public let apple: String
    public let taken: Date
    public let jpeg: Data

    public init(apple: String, taken: Date, jpeg: Data) {
        self.apple = apple; self.taken = taken; self.jpeg = jpeg
    }

    public func form(boundary: String = "SirisOS-\(UUID().uuidString)", zone: TimeZone = .current) -> MultipartForm {
        var form = MultipartForm(boundary: boundary)
        form.add("photo", file: jpeg, filename: "photo.jpg")
        form.add("apple", apple)
        form.add("taken", ISODate.string(taken, in: zone))
        return form
    }
}

struct PhotosGone: Codable { let apple: [String] }
struct PhotosDeleted: Decodable { let deleted: Int }
struct PhotoLeft: Decodable { let ok: Bool }

extension APIClient {
    /// What SirisOS has had, and what may be deleted. It checks each one as it's asked, so give it time.
    /// `album`: the Shortcut deletes them, so its notification needn't ask for a tap.
    public func photoReceipts(album: Bool) async throws -> PhotoReceiptsState {
        let data = try await request("GET", "/api/v1/photo-receipts/phone?album=\(album)", body: nil, timeout: 90)
        return try Self.decoder.decode(PhotoReceiptsState.self, from: data)
    }

    public func sendReceiptPhoto(_ upload: ReceiptPhotoUpload) async throws {
        let form = upload.form()
        _ = try await request("POST", "/api/v1/photo-receipts", body: form.finished(), timeout: 120, contentType: form.contentType)
    }

    /// These are no longer in Apple Photos.
    public func receiptPhotosGone(_ apple: [String]) async throws {
        _ = try await post("/api/v1/photo-receipts/gone", PhotosGone(apple: apple), as: PhotosDeleted.self)
    }

    /// Keep this photo: it isn't offered for deletion again.
    public func leaveReceiptPhoto(_ id: String) async throws {
        _ = try await post("/api/v1/photo-receipts/\(id)/leave", [String: String](), as: PhotoLeft.self)
    }
}
