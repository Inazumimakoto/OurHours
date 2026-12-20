import Foundation
import ImageIO
import OurHoursCore
import Synchronization
import UniformTypeIdentifiers

final class PairAssetStore: Sendable {
    private struct State {
        var pins: [URL: Int] = [:]
        var generation = UUID()
    }
    private let lock = Mutex(State())
    let directory: URL
    private var assetsDirectory: URL { directory.appendingPathComponent("Assets", isDirectory: true) }

    init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("OurHours")) {
        self.directory = directory
    }

    private func path(_ kind: PairAssetKind, _ id: UUID, _ ext: String) -> URL {
        assetsDirectory.appendingPathComponent("\(kind.rawValue)_\(id.uuidString).\(ext)")
    }

    private func resolved(_ kind: PairAssetKind, _ id: UUID) -> URL {
        if kind == .dayPhoto {
            let url = path(kind, id, "heic")
            if FileManager.default.fileExists(atPath: url.path) { return url }
        }
        return path(kind, id, kind == .dayVideo ? "mp4" : "jpg")
    }

    func fileURL(kind: PairAssetKind, id: UUID) -> URL {
        lock.withLock { _ in resolved(kind, id) }
    }

    func exists(kind: PairAssetKind, id: UUID) -> Bool {
        lock.withLock { _ in FileManager.default.fileExists(atPath: resolved(kind, id).path) }
    }

    func loadData(kind: PairAssetKind, id: UUID) -> Data? {
        lock.withLock { _ in
            let url = resolved(kind, id)
            guard let data = try? Data(contentsOf: url) else { return nil }
            touch(url)
            return data
        }
    }

    private func touch(_ url: URL) {
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
    }

    private func exclude(_ excluded: Bool, _ file: URL) {
        var url = file
        var values = URLResourceValues()
        values.isExcludedFromBackup = excluded
        try? url.setResourceValues(values)
    }

    func saveData(_ data: Data, kind: PairAssetKind, id: UUID) throws {
        let heic = kind == .dayPhoto && CGImageSourceCreateWithData(data as CFData, nil)
            .flatMap { CGImageSourceGetType($0) as String? } == UTType.heic.identifier
        try lock.withLock { _ in
            let fm = FileManager.default
            try fm.createDirectory(at: assetsDirectory, withIntermediateDirectories: true)
            let url = path(kind, id, kind == .dayVideo ? "mp4" : heic ? "heic" : "jpg")
            try data.write(to: url, options: .atomic)
            exclude(false, url)
            if kind == .dayPhoto {
                let old = path(kind, id, heic ? "jpg" : "heic")
                if fm.fileExists(atPath: old.path) { try fm.removeItem(at: old) }
            }
            try? fm.removeItem(at: path(kind, id, "evicted"))
        }
    }

    func moveVideo(from source: URL, id: UUID) throws {
        try lock.withLock { _ in
            let fm = FileManager.default
            try fm.createDirectory(at: assetsDirectory, withIntermediateDirectories: true)
            let target = path(.dayVideo, id, "mp4")
            if fm.fileExists(atPath: target.path) {
                _ = try fm.replaceItemAt(target, withItemAt: source, options: .usingNewMetadataOnly)
            } else {
                try fm.moveItem(at: source, to: target)
            }
            exclude(false, target)
            try? fm.removeItem(at: path(.dayVideo, id, "evicted"))
        }
    }

    func thumbnailURL(_ id: UUID) -> URL {
        assetsDirectory.appendingPathComponent("dayPhoto_\(id.uuidString)_thumb.jpg")
    }

    func hasThumbnail(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: thumbnailURL(id).path)
    }

    func saveThumbnail(_ data: Data, id: UUID, synced: Bool = false) throws {
        try lock.withLock { _ in
            try FileManager.default.createDirectory(at: assetsDirectory, withIntermediateDirectories: true)
            try data.write(to: thumbnailURL(id), options: .atomic)
            exclude(synced, thumbnailURL(id))
        }
    }

    func deleteThumbnail(_ id: UUID) { deleteThumbnails([id]) }

    func deleteThumbnails(_ ids: some Sequence<UUID>, clearingEvictions: Bool = false) {
        lock.withLock { _ in
            let fm = FileManager.default
            for id in ids {
                try? fm.removeItem(at: thumbnailURL(id))
                if clearingEvictions {
                    try? fm.removeItem(at: path(.dayPhoto, id, "evicted"))
                    try? fm.removeItem(at: path(.dayVideo, id, "evicted"))
                }
            }
        }
    }

    func deleteData(kind: PairAssetKind, id: UUID) {
        lock.withLock { _ in
            let fm = FileManager.default
            if kind == .dayPhoto {
                try? fm.removeItem(at: thumbnailURL(id))
                try? fm.removeItem(at: path(kind, id, "heic"))
            }
            try? fm.removeItem(at: path(kind, id, "evicted"))
            try? fm.removeItem(at: resolved(kind, id))
        }
    }

    func clearAll() {
        lock.withLock { _ in try? FileManager.default.removeItem(at: assetsDirectory) }
    }

    func needsAutomaticDownload(_ kind: PairAssetKind, _ id: UUID) -> Bool {
        !exists(kind: kind, id: id) && !wasEvicted(kind, id)
    }

    func wasEvicted(_ kind: PairAssetKind, _ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: path(kind, id, "evicted").path)
    }

    func markSynced(_ kind: PairAssetKind, _ id: UUID, generation: UUID? = nil) {
        lock.withLock { state in
            guard generation == nil || state.generation == generation else { return }
            exclude(true, resolved(kind, id))
            if kind == .dayPhoto && hasThumbnail(id) { exclude(true, thumbnailURL(id)) }
        }
    }

    func resetSync() {
        lock.withLock { state in
            state.generation = UUID()
            let files = try? FileManager.default.contentsOfDirectory(at: assetsDirectory, includingPropertiesForKeys: [.isExcludedFromBackupKey])
            for file in files ?? [] where (try? file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup) == true {
                exclude(false, file)
            }
        }
    }

    final class Lease: Sendable {
        let release: @Sendable () -> Void
        init(_ release: @escaping @Sendable () -> Void) { self.release = release }
        deinit { release() }
    }

    func pin(_ kind: PairAssetKind, _ id: UUID) -> Lease {
        let key = path(kind, id, "pin")
        lock.withLock { state in
            state.pins[key, default: 0] += 1
            touch(resolved(kind, id))
        }
        return Lease { [self] in
            lock.withLock { state in
                state.pins[key, default: 0] -= 1
                if state.pins[key] == 0 { state.pins[key] = nil }
            }
        }
    }

    var generation: UUID { lock.withLock { $0.generation } }

    // Only confirmed assets in the current journal are candidates. A marker survives
    // termination between removal and the next sync. Only a successful save clears it.
    func trim(_ kind: PairAssetKind, ids: Set<UUID>, generation: UUID,
              limit: Int = 500 * 1024 * 1024) -> [UUID] {
        guard kind != .avatar else { return [] }
        var candidates: [(id: UUID, url: URL, date: Date, size: Int)] = []
        var total = 0
        for id in ids {
            let url = fileURL(kind: kind, id: id)
            guard let info = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isExcludedFromBackupKey]),
                  let size = info.fileSize, let date = info.contentModificationDate, info.isExcludedFromBackup == true else { continue }
            candidates.append((id, url, date, size))
            total += size
        }
        var removed: [UUID] = []
        for item in candidates.sorted(by: { $0.date < $1.date }) {
            guard total > limit, !Task.isCancelled, self.generation == generation else { break }
            let id = item.id
            var preview: Data?
            if kind == .dayPhoto {
                if let data = try? Data(contentsOf: thumbnailURL(id)), CGImageSourceCreateWithData(data as CFData, nil)
                    .flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }) != nil {
                    preview = data
                } else if let data = try? Data(contentsOf: item.url, options: .mappedIfSafe) {
                    preview = PhotoMetadataProcessor.inlineThumbnail(from: data)
                }
                guard preview != nil else { continue }
            }
            let didRemove = lock.withLock { state -> Bool in
                let url = resolved(kind, id)
                guard state.generation == generation, state.pins[path(kind, id, "pin")] == nil,
                      url == item.url, let info = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isExcludedFromBackupKey]),
                      info.contentModificationDate == item.date, info.isExcludedFromBackup == true else { return false }
                let marker = path(kind, id, "evicted")
                do {
                    if let preview {
                        try preview.write(to: thumbnailURL(id), options: .atomic)
                        exclude(true, thumbnailURL(id))
                    }
                    try Data().write(to: marker, options: .atomic)
                    try FileManager.default.removeItem(at: url)
                    return true
                } catch {
                    try? FileManager.default.removeItem(at: marker)
                    return false
                }
            }
            if didRemove { removed.append(id); total -= item.size }
        }
        return removed
    }
}
