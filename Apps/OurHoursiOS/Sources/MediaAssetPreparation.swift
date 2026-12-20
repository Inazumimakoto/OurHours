import AVFoundation
import CryptoKit
import Foundation
import Synchronization
import OurHoursCore
@preconcurrency import Photos

enum MediaPreparation {
    case ready(DayPhotoAttachment)
    case duplicate(String)
    case missing, unsupported, retry

    static func resource(for asset: PHAsset) -> PHAssetResource? {
        let movie = asset.mediaType == .video
        let resources = PHAssetResource.assetResources(for: asset)
        let types: [PHAssetResourceType] = movie ? [.fullSizeVideo, .video] : [.fullSizePhoto, .photo]
        return types.compactMap({ type in resources.first { $0.type == type } }).first
    }

    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func isUnsupportedAVError(_ error: Error) -> Bool {
        let unsupportedCodes: Set<AVError.Code> = [
            .operationNotSupportedForAsset,
            .operationNotSupportedForPreset,
            .fileFormatNotRecognized,
            .fileFailedToParse,
            .decoderNotFound,
            .decodeFailed,
            .formatUnsupported,
            .maximumFileSizeReached
        ]
        var stack: [NSError] = [error as NSError]
        var visited = Set<ObjectIdentifier>()
        while let current = stack.popLast() {
            guard visited.insert(ObjectIdentifier(current)).inserted else { continue }
            if current.domain == AVFoundationErrorDomain,
               let code = AVError.Code(rawValue: current.code),
               unsupportedCodes.contains(code) {
                return true
            }
            if let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError {
                stack.append(underlying)
            }
            if let multiple = current.userInfo[NSMultipleUnderlyingErrorsKey] as? [NSError] {
                stack.append(contentsOf: multiple)
            }
        }
        return false
    }

    static func prepare(_ entry: MediaImportEntry, pairID: UUID?, author: PeerRole?, store: PairAssetStore, knownHashes: Set<String>,
                        onProgress: (@Sendable (Double) -> Void)? = nil) async -> Self {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return .retry }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [entry.assetID], options: nil).firstObject else {
            return .missing
        }
        let movie = asset.mediaType == .video
        guard let resource = resource(for: asset) else { return .unsupported }
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension((resource.originalFilename as NSString).pathExtension)
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let input = ResourceBytes(keepBytes: true, file: movie ? url : nil)
            let hash = try await input.read(resource, network: true)
            try Task.checkCancellation()
            if knownHashes.contains(hash) { return .duplicate(hash) }
            let destination = entry.destination
            let coord = asset.location?.coordinate
            let day = destination.dayKey ?? asset.creationDate.map { EncounterCalendarAggregator.dayKey(for: $0) }
                ?? destination.fallbackDayKey ?? EncounterCalendarAggregator.dayKey(for: .now)
            let result = DayPhotoAttachment(
                id: entry.id, pairID: pairID, dayKey: day, authorRole: author,
                mediaKind: movie ? .video : .photo, durationSeconds: movie ? asset.duration : nil,
                contentFingerprint: hash, thumbnailAssetID: movie ? entry.thumbnailID : nil,
                placeTagID: destination.placeTagID,
                coordinate: destination.overrideCoordinate ?? coord.map { GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude) },
                capturedAt: asset.creationDate, locationName: destination.overrideLocationName, planID: destination.planID
            )
            if movie {
                guard let video = try await PhotoMetadataProcessor.processDayVideo(from: url, onProgress: onProgress) else { return .unsupported }
                defer { try? FileManager.default.removeItem(at: video.file) }
                try Task.checkCancellation()
                try store.saveData(video.thumbnailJPEGData, kind: .dayPhoto, id: entry.thumbnailID)
                do { try store.moveVideo(from: video.file, id: entry.id) }
                catch { store.deleteData(kind: .dayPhoto, id: entry.thumbnailID); throw error }
            } else {
                let raw = try input.bytes()
                guard let photo = PhotoMetadataProcessor.processDayPhoto(from: raw) else { return .unsupported }
                try Task.checkCancellation()
                try store.saveData(photo.imageData, kind: .dayPhoto, id: entry.id)
                if let preview = photo.thumbnail { try? store.saveThumbnail(preview, id: entry.id) }
            }
            return .ready(result)
        } catch let error as PHPhotosError where [.missingResource, .identifierNotFound].contains(error.code) {
            return .missing
        } catch let error as PHPhotosError where [.invalidResource, .requestNotSupportedForAsset].contains(error.code) {
            return .unsupported
        } catch {
            // AVFoundation can wrap a decoder or format error in a generic export failure.
            if isUnsupportedAVError(error) {
                return .unsupported
            }
            return .retry
        }
    }
}

// PhotoKit delivers the bytes of the selected resource in order. Hash before
// decoding, including when only matching an original in the user's library.
final class ResourceBytes: Sendable {
    private struct State {
        var hash = SHA256()
        var data = Data()
        var file: FileHandle?
        var error: Error?
        var request: PHAssetResourceDataRequestID?
        var cancelled = false
    }
    private let state = Mutex(State())
    private let keepBytes: Bool
    private let url: URL
    private let ownsURL: Bool
    private let threshold: Int

    init(keepBytes: Bool, file: URL? = nil, memoryLimit: Int = 24 * 1024 * 1024) {
        self.keepBytes = keepBytes
        ownsURL = file == nil
        url = file ?? URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        threshold = file == nil ? memoryLimit : 0
    }

    deinit {
        // Movie URLs belong to prepare(), including across its async transcode.
        if ownsURL { try? FileManager.default.removeItem(at: url) }
    }

    func append(_ chunk: Data) {
        state.withLock { value in
            guard !value.cancelled, value.error == nil else { return }
            value.hash.update(data: chunk)
            guard keepBytes else { return }
            do {
                if value.file == nil && value.data.count + chunk.count > threshold {
                    try value.data.write(to: url)
                    value.data = Data()
                    value.file = try FileHandle(forWritingTo: url)
                    try value.file?.seekToEnd()
                }
                if let file = value.file { try file.write(contentsOf: chunk) }
                else { value.data.append(chunk) }
            } catch { value.error = error }
        }
    }

    func finish() throws -> String {
        try state.withLock { value in
            try value.file?.close()
            value.request = nil
            if value.cancelled { throw CancellationError() }
            if let error = value.error { throw error }
            return value.hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
    }

    func bytes() throws -> Data {
        try state.withLock { value in
            if value.file != nil { return try Data(contentsOf: url, options: .mappedIfSafe) }
            return value.data
        }
    }

    func read(_ resource: PHAssetResource, network: Bool) async throws -> String {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let options = PHAssetResourceRequestOptions()
                options.isNetworkAccessAllowed = network
                let id = PHAssetResourceManager.default().requestData(for: resource, options: options) { [self] in
                    append($0)
                } completionHandler: { error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume() }
                }
                if state.withLock({ $0.request = id; return $0.cancelled }) {
                    PHAssetResourceManager.default().cancelDataRequest(id)
                }
            }
            return try finish()
        } onCancel: {
            if let id = self.state.withLock({ $0.cancelled = true; return $0.request }) {
                PHAssetResourceManager.default().cancelDataRequest(id)
            }
        }
    }
}
