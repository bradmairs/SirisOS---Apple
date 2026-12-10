import Photos
import SwiftUI
import UIKit
import SirisKit

/// 0.10.0: photos taken on a SirisTrails walk go to that walk by themselves, from Apple Photos.
/// Off until turned on in Settings (it asks to read the library). When the app opens, at most every half hour, it asks
/// SirisOS which recent walks want photos, finds the pictures taken during each (on or near the route, or with no
/// location) and sends each as a 2048 px JPEG with a small thumbnail. Nothing in Apple Photos is changed.
@MainActor
final class TrailPhotoSync: ObservableObject {
    static let shared = TrailPhotoSync()

    @Published private(set) var enabled: Bool
    @Published private(set) var syncing = false
    @Published private(set) var lastResult: String?
    @Published private(set) var lastRun: Date?

    private let defaults = UserDefaults.standard
    private let every: TimeInterval = 30 * 60

    private init() {
        enabled = defaults.bool(forKey: "trailPhotos.enabled")
        lastRun = defaults.object(forKey: "trailPhotos.lastRun") as? Date
        lastResult = defaults.string(forKey: "trailPhotos.lastResult")
    }

    var access: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }

    func turnOn(api: APIClient) async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            finish("SirisOS can't see your photos. Allow it in Settings → Privacy & Security → Photos → SirisOS.")
            return
        }
        enabled = true
        defaults.set(true, forKey: "trailPhotos.enabled")
        await sync(api: api, force: true)
    }

    func turnOff() {
        enabled = false
        defaults.set(false, forKey: "trailPhotos.enabled")
    }

    func syncIfDue(api: APIClient) async {
        guard enabled else { return }
        if let lastRun, Date().timeIntervalSince(lastRun) < every { return }
        await sync(api: api)
    }

    func sync(api: APIClient, force: Bool = false) async {
        guard enabled, !syncing, await api.isPaired else { return }
        let status = access
        guard status == .authorized || status == .limited else {
            finish("SirisOS can't see your photos any more. Allow it in Settings → Privacy & Security → Photos → SirisOS.")
            return
        }
        syncing = true
        defer { syncing = false }
        do {
            let wanted = try await api.walksWantingPhotos()
            var sent = 0
            for walk in wanted.walks {
                guard let range = TrailPhotoPicker.window(walk, nearMinutes: wanted.near_minutes) else { continue }
                let assets = Self.assets(in: range)
                let candidates = assets.values.compactMap { asset -> PhotoCandidate? in
                    guard let taken = asset.creationDate else { return nil }
                    return PhotoCandidate(id: asset.localIdentifier, taken: taken,
                                          lat: asset.location?.coordinate.latitude, lon: asset.location?.coordinate.longitude)
                }
                for pick in TrailPhotoPicker.pick(candidates, for: walk, nearMinutes: wanted.near_minutes, nearRouteM: wanted.near_route_m) {
                    guard let asset = assets[pick.id], let upload = await Self.upload(asset, pick, walk: walk.id) else { continue }
                    let result = try await api.uploadWalkPhoto(upload)
                    if result.skipped != true { sent += 1 }
                }
            }
            lastRun = Date()
            defaults.set(lastRun, forKey: "trailPhotos.lastRun")
            finish(sent == 0 ? "No new walk photos." : "Added \(sent) photo\(sent == 1 ? "" : "s") to your walks.")
        } catch is CancellationError {
        } catch {
            finish("Couldn't send walk photos: \(error.localizedDescription)")
        }
    }

    private func finish(_ text: String) {
        lastResult = text
        defaults.set(text, forKey: "trailPhotos.lastResult")
    }

    /// The library's pictures taken in the range, by Apple id.
    private static func assets(in range: ClosedRange<Date>) -> [String: PHAsset] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@", range.lowerBound as NSDate, range.upperBound as NSDate)
        options.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
        var out: [String: PHAsset] = [:]
        PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in out[asset.localIdentifier] = asset }
        return out
    }

    private static func upload(_ asset: PHAsset, _ pick: PhotoCandidate, walk: String) async -> WalkPhotoUpload? {
        guard let big = await image(asset, side: 2048), let full = big.jpegData(compressionQuality: 0.8), full.count < 8_000_000,
              let small = await image(asset, side: 480), let thumb = small.jpegData(compressionQuality: 0.7), thumb.count < 500_000
        else { return nil }
        return WalkPhotoUpload(walkID: walk, apple: pick.id, full: full, thumb: thumb, taken: pick.taken, lat: pick.lat, lon: pick.lon,
                               width: Int(big.size.width * big.scale), height: Int(big.size.height * big.scale))
    }

    /// The photo, fitted within side × side pixels (from iCloud if it's only there).
    private static func image(_ asset: PHAsset, side: CGFloat) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = true
        options.isSynchronous = false
        return await withCheckedContinuation { done in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit,
                                                  options: options) { image, _ in
                done.resume(returning: image)
            }
        }
    }
}

/// Settings: walk photos from Apple Photos (0.10.0).
struct TrailPhotosSection: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var photos = TrailPhotoSync.shared

    var body: some View {
        Section {
            Toggle("Add walk photos from Apple Photos", isOn: Binding(get: { photos.enabled }, set: { on in
                if on { Task { await photos.turnOn(api: model.api) } } else { photos.turnOff() }
            }))
            if photos.enabled {
                if let result = photos.lastResult { Text(result).font(.footnote).foregroundStyle(.secondary) }
                Button(photos.syncing ? "Looking…" : "Look now") { Task { await photos.sync(api: model.api, force: true) } }
                    .disabled(photos.syncing)
            }
        } header: {
            Text("SirisTrails")
        } footer: {
            Text("Photos you take on a walk or hike are added to it in SirisTrails when you open the app: ones taken during it, from 20 minutes before to after, on or near the route. Ones you remove from a walk aren't added again, and Apple Photos isn't changed.")
        }
    }
}
