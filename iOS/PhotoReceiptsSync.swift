import BackgroundTasks
import ImageIO
import Photos
import SwiftUI
import UIKit
import Vision
import SirisKit

/// 0.29.0: receipts from Apple Photos (SirisOS 12.97). Off until turned on in Settings.
///
/// Each night, while the iPhone charges, this reads the writing in recent photos on the phone itself, and sends the
/// ones that read like a receipt to SirisOS, which files them. Nothing else leaves the phone.
///
/// A photo is deleted only when SirisOS says it may go, asked for afresh each time: its entry is there and its picture
/// reads back the same. iOS always asks before an app deletes photos, so there's one tap, on the receipts page the
/// morning's notification opens. With the album turned on, the photos go in an album instead, for a Shortcut to delete.
@MainActor
final class PhotoReceiptsSync: ObservableObject {
    static let shared = PhotoReceiptsSync()
    nonisolated static let nightTask = "com.bradmairs.sirisos.receipts"
    nonisolated static let albumName = "Filed by SirisOS"

    enum Problem: LocalizedError {
        case off, noAccess, busy, serverOff, album

        var errorDescription: String? {
            switch self {
            case .off: return "Turn on Receipts from Photos in the SirisOS app's Settings first."
            case .noAccess: return "SirisOS needs all your photos for this. Choose Full Access in Settings → Privacy & Security → Photos → SirisOS."
            case .busy: return "SirisOS is already looking through your photos."
            case .serverOff: return "Receipts from photos is turned off on SirisOS's Jobs page."
            case .album: return "The album couldn't be made to match what's safely filed, so nothing should be deleted."
            }
        }
    }

    @Published private(set) var enabled: Bool
    /// Put the photos that may go in an album, for a Shortcut to delete with no tap.
    @Published private(set) var useAlbum: Bool
    @Published private(set) var working = false
    @Published private(set) var lastResult: String?
    @Published private(set) var ready: [ReadyPhoto] = []
    @Published private(set) var waiting = 0

    private let api = APIClient(store: KeychainCredentialStore())
    private let defaults = UserDefaults.standard

    private init() {
        enabled = defaults.bool(forKey: "photoReceipts.enabled")
        useAlbum = defaults.bool(forKey: "photoReceipts.album")
        lastResult = defaults.string(forKey: "photoReceipts.lastResult")
    }

    /// Photos read on this phone that weren't receipts: not read again.
    private var looked: [String] {
        get { defaults.stringArray(forKey: "photoReceipts.looked") ?? [] }
        set { defaults.set(Array(newValue.suffix(5000)), forKey: "photoReceipts.looked") }
    }

    private func say(_ text: String) {
        lastResult = text
        defaults.set(text, forKey: "photoReceipts.lastResult")
    }

    // MARK: On and off

    func turnOn() async {
        guard await PHPhotoLibrary.requestAuthorization(for: .readWrite) == .authorized else {
            say(Problem.noAccess.localizedDescription)
            return
        }
        enabled = true
        defaults.set(true, forKey: "photoReceipts.enabled")
        scheduleNight()
        await runNow()
    }

    func turnOff() {
        enabled = false
        defaults.set(false, forKey: "photoReceipts.enabled")
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.nightTask)
    }

    func setAlbum(_ on: Bool) {
        useAlbum = on
        defaults.set(on, forKey: "photoReceipts.album")
    }

    // MARK: Each night

    /// At launch: iOS starts the app for this at night, while it charges, when it sees fit.
    func start() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.nightTask, using: nil) { task in
            Task { @MainActor in await PhotoReceiptsSync.shared.night(task) }
        }
        scheduleNight()
    }

    func scheduleNight() {
        guard enabled else { return }
        let request = BGProcessingTaskRequest(identifier: Self.nightTask)
        request.requiresExternalPower = true
        request.requiresNetworkConnectivity = true
        request.earliestBeginDate = ReceiptPicker.nextNight(after: Date())
        try? BGTaskScheduler.shared.submit(request)
    }

    private func night(_ task: BGTask) async {
        scheduleNight()
        let work = Task { @MainActor in _ = try? await self.sync(until: Date().addingTimeInterval(15 * 60)) }
        task.expirationHandler = { work.cancel() }
        await work.value
        task.setTaskCompleted(success: !work.isCancelled)
    }

    /// The app opened: catch up if last night's look didn't happen, for a little while only.
    func syncIfDue() async {
        guard enabled else { return }
        if let last = defaults.object(forKey: "photoReceipts.lastRun") as? Date, Date().timeIntervalSince(last) < 6 * 3600 { return }
        _ = try? await sync(until: Date().addingTimeInterval(60))
    }

    func runNow() async {
        do { _ = try await sync(until: Date().addingTimeInterval(5 * 60)) } catch { say(error.localizedDescription) }
    }

    // MARK: Looking and sending

    /// Look through recent photos, send the likely receipts, and find out which photos may go. Returns how many were sent.
    @discardableResult
    func sync(until: Date) async throws -> Int {
        guard enabled, await api.isPaired else { throw Problem.off }
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            say(Problem.noAccess.localizedDescription)
            throw Problem.noAccess
        }
        guard !working else { throw Problem.busy }
        working = true
        defer { working = false }
        let state = try await refresh()
        guard state.on else {
            say(Problem.serverOff.localizedDescription)
            throw Problem.serverOff
        }
        let assets = Self.recent(days: state.days)
        let candidates = assets.values.compactMap { asset -> ReceiptCandidate? in
            guard let taken = asset.creationDate else { return nil }
            return ReceiptCandidate(id: asset.localIdentifier, taken: taken, screenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                                    favourite: asset.isFavorite, deletable: asset.canPerform(.delete))
        }
        var sent = 0, left = 0
        for photo in ReceiptPicker.toLookAt(candidates, state: state, looked: Set(looked), now: Date()) {
            if Task.isCancelled || Date() > until { left += 1; continue }
            guard let asset = assets[photo.id], let small = await Self.jpeg(asset, side: 2000) else { continue }  // not down from iCloud: next time
            switch await Self.read(small) {
            case .failed: continue  // next time
            case .notReceipt: looked.append(photo.id)
            case .receipt:
                guard let full = await Self.jpeg(asset, side: 4032) else { continue }
                try await api.sendReceiptPhoto(ReceiptPhotoUpload(apple: photo.id, taken: photo.taken, jpeg: full))
                sent += 1
            }
        }
        if left == 0 { defaults.set(Date(), forKey: "photoReceipts.lastRun") }
        let more = left > 0 ? " \(left) more to look at next time." : ""
        say((sent == 0 ? "No new receipts." : "Sent \(sent) photo\(sent == 1 ? "" : "s") for SirisAI to read.") + more)
        return sent
    }

    /// What SirisOS has filed, and which photos may go; tells it which have gone already, and brings the album into line.
    @discardableResult
    func refresh() async throws -> PhotoReceiptsState {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { throw Problem.noAccess }
        let state = try await api.photoReceipts(album: useAlbum)
        let there = Self.assets(state.filed)
        let gone = ReceiptPicker.gone(filed: state.filed, inLibrary: Set(there.keys))
        if !gone.isEmpty { try await api.receiptPhotosGone(gone) }
        // One you've since made a favourite is one you want.
        ready = state.ready.filter { there[$0.apple].map { !$0.isFavorite } ?? false }
        waiting = state.waiting
        if useAlbum { try await Self.fillAlbum(ready.map(\.apple)) }
        return state
    }

    // MARK: Deleting

    /// Ask SirisOS again which may go, then ask iOS to delete just those. iOS shows its own question.
    func deleteReady() async {
        guard !working else { return }
        working = true
        defer { working = false }
        do {
            try await refresh()
            let going = ready.map(\.apple)
            guard !going.isEmpty else { return }
            try await Self.delete(going)
            try? await api.receiptPhotosGone(going)
            ready = []
            say("Deleted \(going.count) photo\(going.count == 1 ? "" : "s"). They're in Recently Deleted in Photos for now.")
        } catch let error as PHPhotosError where error.code == .userCancelled {
            say("Nothing was deleted.")
        } catch {
            say(error.localizedDescription)
        }
    }

    func keep(_ photo: ReadyPhoto) async {
        do {
            try await api.leaveReceiptPhoto(photo.id)
            ready.removeAll { $0.id == photo.id }
        } catch {
            say(error.localizedDescription)
        }
    }

    // MARK: Apple Photos (off the main thread where it's slow)

    nonisolated private static func delete(_ ids: [String]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil))
        }
    }

    nonisolated private static func recent(days: Int) -> [String: PHAsset] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@", Date().addingTimeInterval(-Double(days) * 86_400) as NSDate)
        options.includeAssetSourceTypes = [.typeUserLibrary]
        return collect(PHAsset.fetchAssets(with: .image, options: options))
    }

    nonisolated static func assets(_ ids: [String]) -> [String: PHAsset] {
        ids.isEmpty ? [:] : collect(PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil))
    }

    nonisolated private static func collect(_ found: PHFetchResult<PHAsset>) -> [String: PHAsset] {
        var out: [String: PHAsset] = [:]
        found.enumerateObjects { asset, _, _ in out[asset.localIdentifier] = asset }
        return out
    }

    /// The photo as a JPEG, the right way up, no more than `side` pixels on its longest side (from iCloud if it's only there).
    nonisolated private static func jpeg(_ asset: PHAsset, side: Int) async -> Data? {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        let original: Data? = await withCheckedContinuation { done in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in done.resume(returning: data) }
        }
        guard let original, let source = CGImageSourceCreateWithData(original as CFData, nil) else { return nil }
        let how: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                    kCGImageSourceThumbnailMaxPixelSize: side]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, how as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.9)
    }

    private enum Reading: Sendable { case receipt, notReceipt, failed }

    /// Read on the phone by Apple's Vision. A photo with a face in it is never a receipt to send.
    nonisolated private static func read(_ jpeg: Data) async -> Reading {
        await Task.detached(priority: .utility) {
            let text = VNRecognizeTextRequest()
            text.recognitionLevel = .accurate
            text.usesLanguageCorrection = false
            let faces = VNDetectFaceRectanglesRequest()
            do { try VNImageRequestHandler(data: jpeg).perform([text, faces]) } catch { return Reading.failed }
            guard (faces.results ?? []).isEmpty else { return .notReceipt }
            let lines = (text.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return ReceiptPicker.looksLikeReceipt(lines) ? .receipt : .notReceipt
        }.value
    }

    // MARK: The album, for a Shortcut

    nonisolated private static func album() -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", albumName)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
    }

    /// Make the album hold exactly these. Throws when it doesn't, so a Shortcut stops before it deletes anything.
    nonisolated private static func fillAlbum(_ ids: [String]) async throws {
        if album() == nil {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
            }
        }
        guard let album = album() else { throw Problem.album }
        let holds = { Array(collect(PHAsset.fetchAssets(in: album, options: nil)).keys) }
        let change = ReceiptPicker.album(now: holds(), ready: ids)
        if !change.add.isEmpty || !change.remove.isEmpty {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCollectionChangeRequest(for: album)
                if !change.add.isEmpty { request?.addAssets(PHAsset.fetchAssets(withLocalIdentifiers: change.add, options: nil)) }
                if !change.remove.isEmpty { request?.removeAssets(PHAsset.fetchAssets(withLocalIdentifiers: change.remove, options: nil)) }
            }
        }
        guard Set(holds()).isSubset(of: Set(ids)) else { throw Problem.album }
    }
}

/// The morning's notification opens the photos to delete in a sheet of their own, and asks iOS straight away.
struct PhotoReceiptsView: View {
    @Environment(\.dismiss) private var dismiss
    var askStraightAway = false

    var body: some View {
        NavigationStack {
            PhotoReceiptsList(askStraightAway: askStraightAway)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// The receipts filed from Photos whose photos may go: a page in Settings, or in the notification's sheet.
struct PhotoReceiptsList: View {
    @ObservedObject var receipts = PhotoReceiptsSync.shared
    var askStraightAway = false
    @State private var loading = true

    var body: some View {
        List {
            if !receipts.enabled {
                Text("Turn on Receipts from Photos in the app's Settings.")
            } else if loading {
                HStack { ProgressView(); Text("Checking what's safely filed…").foregroundStyle(.secondary) }
            } else {
                if receipts.ready.isEmpty {
                    Text(receipts.waiting > 0 ? "SirisAI is still reading \(receipts.waiting). Come back in a while." : "No photos to delete.")
                } else {
                    Section {
                        ForEach(receipts.ready) { photo in
                            HStack(spacing: 12) {
                                PhotoThumb(apple: photo.apple)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(photo.title)
                                    Text(photo.place).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            .swipeActions { Button("Keep photo") { Task { await receipts.keep(photo) } } }
                        }
                    } footer: {
                        Text("Each is filed, and its picture is kept with it. Swipe one to keep its photo.")
                    }
                    Section {
                        Button("Delete \(receipts.ready.count) photo\(receipts.ready.count == 1 ? "" : "s")", role: .destructive) {
                            Task { await receipts.deleteReady() }
                        }
                        .disabled(receipts.working)
                    }
                }
                if let result = receipts.lastResult { Text(result).font(.footnote).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Receipts from Photos")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if receipts.enabled { _ = try? await receipts.refresh() }
            loading = false
            if askStraightAway, receipts.enabled, !receipts.useAlbum { await receipts.deleteReady() }
        }
    }
}

private struct PhotoThumb: View {
    let apple: String
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { Color.gray.opacity(0.2) }
        }
        .frame(width: 48, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
        .onAppear {
            guard let asset = PhotoReceiptsSync.assets([apple])[apple] else { return }
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 144, height: 192), contentMode: .aspectFill, options: options) { found, _ in
                Task { @MainActor in if let found { image = found } }
            }
        }
    }
}

/// Settings: receipts from Apple Photos (0.29.0).
struct PhotoReceiptsSection: View {
    @ObservedObject var receipts = PhotoReceiptsSync.shared

    var body: some View {
        Section {
            Toggle("Receipts from Photos", isOn: Binding(get: { receipts.enabled }, set: { on in
                if on { Task { await receipts.turnOn() } } else { receipts.turnOff() }
            }))
            if let result = receipts.lastResult { Text(result).font(.footnote).foregroundStyle(.secondary) }
            if receipts.enabled {
                Button(receipts.working ? "Looking…" : "Look now") { Task { await receipts.runNow() } }.disabled(receipts.working)
                // 0.29.1: a page, not a sheet. The sheet closed as soon as its list had loaded, and took Settings with
                // it: most likely because a sheet on a Section is put on each of its rows, and they fought over it.
                NavigationLink("Photos to delete") { PhotoReceiptsList() }
                Toggle("Delete with a Shortcut, no tap", isOn: Binding(get: { receipts.useAlbum }, set: { receipts.setAlbum($0) }))
                if receipts.useAlbum {
                    Text("""
                    1. In Settings → Apps → Shortcuts → Advanced, turn on Allow Deleting Without Confirmation.
                    2. In Shortcuts, make an automation for a time of day, set to Run Immediately.
                    3. Add these actions in order: Check Receipts from Photos (SirisOS); Find Photos where Album is "\(PhotoReceiptsSync.albumName)"; Delete Photos.
                    4. Run it once by hand and choose Delete Always.
                    """).font(.footnote).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Receipts")
        } footer: {
            Text("Each night while your iPhone charges, it reads the writing in recent photos on the phone, and sends the ones that look like receipts to your SirisOS to file. Screenshots, favourites and photos with faces are left alone. A photo can only be deleted once SirisOS has checked its entry and picture are there.")
        }
    }
}
