import Foundation
@preconcurrency import Photos
import OurHoursCore

struct MediaImportDestination: Codable, Equatable, Sendable {
    var dayKey: String?
    var planID: UUID?
    var placeTagID: UUID?
    var overrideCoordinate: GeoCoordinate?
    var overrideLocationName: String?
    var fallbackDayKey: String?
    var wishID: UUID?
}

struct MediaImportEntry: Codable, Identifiable, Sendable {
    var id = UUID()
    var thumbnailID = UUID()
    var prepared: DayPhotoAttachment?
    let assetID: String
    let destination: MediaImportDestination
}

/// The queue and the index share a transaction when an import finishes.
struct GeocodedPhotoLocation: Codable {
    let coordinate: GeoCoordinate
    let name: String
}

struct LocalPhotoLibraryIndex: Codable {
    var geocodedLocations: [GeocodedPhotoLocation]?
    var assets: [UUID: Set<String>] = [:]
    var albums: [UUID: String] = [:]
    var folderID: String?
    var unreadableCount: Int?
    var queue: [MediaImportEntry] = []
}

@MainActor
final class MediaImportQueueStore {
    let directory: URL
    private var cache: [String: LocalPhotoLibraryIndex] = [:]

    init(directory: URL) {
        self.directory = directory.appendingPathComponent("PhotoLibrary")
    }

    func read(_ scope: String) throws -> LocalPhotoLibraryIndex {
        if let cached = cache[scope] { return cached }
        let url = directory.appendingPathComponent(scope + ".json")
        do {
            let state = try JSONDecoder().decode(LocalPhotoLibraryIndex.self, from: Data(contentsOf: url))
            cache[scope] = state
            return state
        } catch CocoaError.fileReadNoSuchFile {
            return LocalPhotoLibraryIndex()
        }
    }

    // PhotoKit and the app journal cannot participate in one transaction. Save the
    // placeholder inside PhotoKit's change block so a later launch can recover it.
    struct ExportReceipt: Codable {
        let attachment: UUID
        let identifier: String
        var album: Bool? = nil
    }

    func receiptURL(_ scope: String, id: UUID, album: Bool) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("\(scope).\(album ? "album" : "asset").\(id).export.json")
    }

    /// A limited library cannot distinguish a deleted item from a hidden one.
    @discardableResult
    func recoverExport(_ scope: String) throws -> Set<UUID> {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { throw LibraryExportError.permission }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var unverified = Set<UUID>()
        for file in files where file.lastPathComponent.hasPrefix(scope + ".") && file.lastPathComponent.hasSuffix(".export.json") {
            let receipt = try JSONDecoder().decode(ExportReceipt.self, from: Data(contentsOf: file))
            let ids = [receipt.identifier]
            let album = receipt.album == true
            let exists = album ? PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: ids, options: nil).count > 0
                               : PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).count > 0
            if exists {
                try update(scope) {
                    if album { $0.albums[receipt.attachment] = receipt.identifier }
                    else { $0.assets[receipt.attachment, default: []].insert(receipt.identifier) }
                }
            } else if PHPhotoLibrary.authorizationStatus(for: .readWrite) != .authorized {
                unverified.insert(receipt.attachment)
                continue
            }
            try FileManager.default.removeItem(at: file)
        }
        return unverified
    }

    func adoptLocalMedia(into scope: String) throws {
        guard scope != "local" else { return }
        // Receipts may be the only local state after an interrupted PhotoKit change.
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        for file in try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where file.lastPathComponent.hasPrefix("local.") && file.lastPathComponent.hasSuffix(".export.json") {
            let suffix = file.lastPathComponent.dropFirst("local.".count)
            var target = directory.appendingPathComponent("\(scope).\(suffix)")
            if fm.fileExists(atPath: target.path) {
                target = directory.appendingPathComponent("\(scope).\(UUID()).\(suffix)")
            }
            try fm.moveItem(at: file, to: target)
        }
        let local = try read("local")
        guard !local.assets.isEmpty || !local.queue.isEmpty || !local.albums.isEmpty else { return }
        try update(scope) { state in
            for (photo, ids) in local.assets { state.assets[photo, default: []].formUnion(ids) }
            state.albums.merge(local.albums) { existing, _ in existing }
            state.folderID = state.folderID ?? local.folderID
            let existing = Set(state.queue.map(\.id))
            state.queue.append(contentsOf: local.queue.filter { !existing.contains($0.id) })
        }
        try update("local") { $0 = LocalPhotoLibraryIndex() }
    }

    func update(_ scope: String, _ changes: (inout LocalPhotoLibraryIndex) -> Void) throws {
        var state = try read(scope)
        changes(&state)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: directory.appendingPathComponent(scope + ".json"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        cache[scope] = state
    }
}
