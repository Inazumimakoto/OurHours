import AVFoundation
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import OurHoursCore
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import OurHoursiOS

struct MediaTransferAndStorageTests {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("OurHoursiOSTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSolidJPEG(width: Int, height: Int, color: UIColor) throws -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        let image = renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try #require(image.jpegData(compressionQuality: 0.9))
    }

    private func makeHighFrequencyNoiseJPEG(width: Int, height: Int) throws -> Data {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        var seed: UInt64 = 0x1234_5678_9ABC_DEF0
        for index in stride(from: 0, to: bytes.count, by: 4) {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            bytes[index] = UInt8((seed >> 32) & 0xFF)
            bytes[index + 1] = UInt8((seed >> 40) & 0xFF)
            bytes[index + 2] = UInt8((seed >> 48) & 0xFF)
            bytes[index + 3] = 255
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let cgImage = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, cgImage, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func assetStoreSeparatesThumbnailFromFullAssetAndCleansUpSafely() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = PairAssetStore(directory: dir)
        let photoA = UUID()
        let photoB = UUID()
        let videoID = UUID()

        try store.saveThumbnail(Data("thumb-a".utf8), id: photoA)
        try store.saveThumbnail(Data("thumb-b".utf8), id: photoB)

        // Thumbnail alone must never be mistaken for the full asset.
        #expect(store.hasThumbnail(photoA))
        #expect(!store.exists(kind: .dayPhoto, id: photoA))
        #expect(store.loadData(kind: .dayPhoto, id: photoA) == nil)

        // Saving full asset keeps them distinct; deleting thumbnail preserves full asset.
        try store.saveData(Data("full-a".utf8), kind: .dayPhoto, id: photoA)
        try store.saveData(Data("full-b".utf8), kind: .dayPhoto, id: photoB)
        try store.saveData(Data("video-mp4".utf8), kind: .dayVideo, id: videoID)

        store.deleteThumbnail(photoA)
        #expect(!store.hasThumbnail(photoA))
        #expect(store.exists(kind: .dayPhoto, id: photoA))
        #expect(store.loadData(kind: .dayPhoto, id: photoA) == Data("full-a".utf8))

        // Batch thumbnail deletion (used on unpair) removes only thumbnails for specified IDs.
        try store.saveThumbnail(Data("thumb-a2".utf8), id: photoA)
        store.deleteThumbnails([photoA])
        #expect(!store.hasThumbnail(photoA))
        #expect(store.hasThumbnail(photoB))
        #expect(store.exists(kind: .dayPhoto, id: photoA))

        // Deleting full photo removes both full photo and its thumbnail.
        store.deleteData(kind: .dayPhoto, id: photoB)
        #expect(!store.exists(kind: .dayPhoto, id: photoB))
        #expect(!store.hasThumbnail(photoB))
        #expect(store.exists(kind: .dayVideo, id: videoID))
    }

    @Test func inlineThumbnailFits48KiBEncryptedLimitEvenForHighFrequencyNoise() throws {
        let config = PairingPayloadCodec.makePairingBundle().localConfiguration
        let assetID = UUID()

        let normalJPEG = try makeSolidJPEG(width: 1600, height: 1200, color: .systemTeal)
        let normalThumb = try #require(PhotoMetadataProcessor.inlineThumbnail(from: normalJPEG))
        let normalEncrypted = try PairSpaceCrypto.encryptThumbnailData(normalThumb, kind: .dayPhoto, assetID: assetID, using: config)
        #expect(normalEncrypted.count <= 48 * 1024)
        let normalImage = try #require(UIImage(data: normalThumb))
        #expect(max(normalImage.size.width, normalImage.size.height) <= 384)

        let noiseJPEG = try makeHighFrequencyNoiseJPEG(width: 1600, height: 1600)
        let noiseThumb = try #require(PhotoMetadataProcessor.inlineThumbnail(from: noiseJPEG))
        let noiseEncrypted = try PairSpaceCrypto.encryptThumbnailData(noiseThumb, kind: .dayPhoto, assetID: assetID, using: config)
        #expect(noiseEncrypted.count <= 48 * 1024)

        // Invalid bytes safely omit thumbnail instead of throwing or returning garbage.
        #expect(PhotoMetadataProcessor.inlineThumbnail(from: Data("not-a-jpeg".utf8)) == nil)
    }

    @Test func processDayPhotoDownscalesLargeImagesToMaxDimension() throws {
        let largeJPEG = try makeSolidJPEG(width: 2400, height: 1600, color: .systemOrange)
        let processed = try #require(PhotoMetadataProcessor.processDayPhoto(from: largeJPEG))
        let outputImage = try #require(UIImage(data: processed.imageData))
        #expect(max(outputImage.size.width, outputImage.size.height) <= 1600)
    }

    @Test func streamingSHA256MatchesOneShotAcrossMultiMegabyteFile() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // 2.5 MiB crosses multiple 1 MiB chunk boundaries.
        let byteCount = (2 * 1024 * 1024) + (512 * 1024) + 137
        var payload = Data(count: byteCount)
        payload.withUnsafeMutableBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            for i in 0..<byteCount {
                ptr[i] = UInt8((i &* 31 &+ 7) & 0xFF)
            }
        }
        let fileURL = dir.appendingPathComponent("sample.bin")
        try payload.write(to: fileURL)

        let expected = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()
        let actual = try MediaPreparation.sha256(of: fileURL)
        #expect(actual == expected)
    }

    @Test func unsupportedAVErrorClassificationHandlesDirectAndNestedErrors() {
        let directAV: Error = AVError(.formatUnsupported)
        let directOpUnsupported: Error = AVError(.operationNotSupportedForAsset)
        let directNS: Error = NSError(domain: AVFoundationErrorDomain, code: AVError.formatUnsupported.rawValue)
        let nestedUnderlying: Error = NSError(
            domain: AVFoundationErrorDomain,
            code: AVError.unknown.rawValue,
            userInfo: [NSUnderlyingErrorKey: directNS]
        )
        let multiUnderlying: Error = NSError(
            domain: NSCocoaErrorDomain,
            code: 256,
            userInfo: [NSMultipleUnderlyingErrorsKey: [
                NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut),
                NSError(domain: AVFoundationErrorDomain, code: AVError.decodeFailed.rawValue)
            ]]
        )
        let transientNetwork: Error = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)

        #expect(MediaPreparation.isUnsupportedAVError(directAV))
        #expect(MediaPreparation.isUnsupportedAVError(directOpUnsupported))
        #expect(MediaPreparation.isUnsupportedAVError(directNS))
        #expect(MediaPreparation.isUnsupportedAVError(nestedUnderlying))
        #expect(MediaPreparation.isUnsupportedAVError(multiUnderlying))
        #expect(!MediaPreparation.isUnsupportedAVError(transientNetwork))
    }

    @Test @MainActor func queueStorePersistsAcrossReloadAndAdoptsLocalMediaAndReceipts() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let photoID = UUID()
        let planID = UUID()
        let entry1 = MediaImportEntry(assetID: "ph-asset-1", destination: .init(dayKey: "2026-12-15", planID: planID))
        let entry2 = MediaImportEntry(assetID: "ph-asset-2", destination: .init(dayKey: "2026-12-15"))

        let store = MediaImportQueueStore(directory: dir)
        try store.update("local") { state in
            state.assets[photoID] = ["ph-local-photo"]
            state.albums[planID] = "ph-local-album"
            state.folderID = "ph-folder-1"
            state.queue = [entry1, entry2]
        }

        // Write an unrecovered export receipt under local scope.
        let receiptID = UUID()
        let localReceiptURL = try store.receiptURL("local", id: receiptID, album: true)
        let receipt = MediaImportQueueStore.ExportReceipt(attachment: receiptID, identifier: "ph-album-pending", album: true)
        try JSONEncoder().encode(receipt).write(to: localReceiptURL, options: .atomic)

        // Simulate app restart with a fresh store instance.
        let reloaded = MediaImportQueueStore(directory: dir)
        let restoredLocal = try reloaded.read("local")
        #expect(restoredLocal.queue.map(\.assetID) == ["ph-asset-1", "ph-asset-2"])
        #expect(restoredLocal.assets[photoID] == ["ph-local-photo"])

        // Adopt local scope into paired scope.
        let pairScope = "pair-scope-test"
        try reloaded.adoptLocalMedia(into: pairScope)

        let adopted = try reloaded.read(pairScope)
        #expect(adopted.assets[photoID] == ["ph-local-photo"])
        #expect(adopted.albums[planID] == "ph-local-album")
        #expect(adopted.folderID == "ph-folder-1")
        #expect(adopted.queue.map(\.id) == [entry1.id, entry2.id])

        // Local state is cleared after adoption.
        let clearedLocal = try reloaded.read("local")
        #expect(clearedLocal.assets.isEmpty && clearedLocal.queue.isEmpty && clearedLocal.albums.isEmpty)

        // Receipt was moved to the pair scope.
        let files = try FileManager.default.contentsOfDirectory(at: reloaded.directory, includingPropertiesForKeys: nil)
        let migratedReceipts = files.filter { $0.lastPathComponent.hasPrefix("\(pairScope).") && $0.lastPathComponent.hasSuffix(".export.json") }
        let remainingLocalReceipts = files.filter { $0.lastPathComponent.hasPrefix("local.") && $0.lastPathComponent.hasSuffix(".export.json") }
        #expect(migratedReceipts.count == 1)
        #expect(remainingLocalReceipts.isEmpty)
    }

    @Test func uploadCheckpointAndPendingRemoteDeletesPersistAndSupportRemoval() {
        let suiteName = "OurHoursiOSTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let cp = UploadCheckpoint(defaults: defaults, key: "cp.zone1")
        cp.insert("dayPhoto:1")
        cp.insert("dayPhoto:2")
        #expect(cp.count == 2)
        #expect(cp.contains("dayPhoto:1"))

        // Reload from UserDefaults
        let cpReloaded = UploadCheckpoint(defaults: defaults, key: "cp.zone1")
        #expect(cpReloaded.contains("dayPhoto:1"))
        cpReloaded.remove("dayPhoto:1")
        #expect(!cpReloaded.contains("dayPhoto:1"))
        #expect(UploadCheckpoint(defaults: defaults, key: "cp.zone1").count == 1)

        // PendingRemoteDeletes
        let deletes = PendingRemoteDeletes(defaults: defaults, key: "del.zone1")
        deletes.insert("dayPhoto:1")
        #expect(PendingRemoteDeletes(defaults: defaults, key: "del.zone1").contains("dayPhoto:1"))
        deletes.remove("dayPhoto:1")
        #expect(!PendingRemoteDeletes(defaults: defaults, key: "del.zone1").contains("dayPhoto:1"))
    }

    @Test @MainActor func assetDownloadSlotWakesWaitersIndependentlyOfSingleWaiterCancellation() async {
        let slot = AssetDownloadSlot(hasUrgentTask: true)
        let idA = UUID()
        let idB = UUID()
        var finishedB = false

        let waiterA = Task { @MainActor in
            await withTaskCancellationHandler {
                await withCheckedContinuation { cont in
                    slot.waiters[idA] = cont
                }
            } onCancel: {
                Task { @MainActor in
                    slot.waiters.removeValue(forKey: idA)?.resume()
                }
            }
        }

        let waiterB = Task { @MainActor in
            await withCheckedContinuation { cont in
                slot.waiters[idB] = cont
            }
            finishedB = true
        }

        // Let both waiters register.
        await Task.yield()
        #expect(slot.waiters.count == 2)

        // Cancelling waiter A must not disturb waiter B.
        waiterA.cancel()
        await waiterA.value
        await Task.yield()
        #expect(!finishedB)
        #expect(slot.waiters.count == 1)

        // Finishing the slot wakes waiter B.
        slot.finishAll()
        await waiterB.value
        #expect(finishedB)
        #expect(slot.waiters.isEmpty)
    }

    @Test func mediaTransferProgressClampsOverallFraction() {
        let empty = MediaTransferProgress(phase: .importing, completedCount: 0, totalCount: 0, currentItemFraction: 0.5, detailText: "")
        #expect(empty.overallFraction == 0)

        let mid = MediaTransferProgress(phase: .uploading, completedCount: 3, totalCount: 10, currentItemFraction: 0.5, detailText: "")
        #expect(abs(mid.overallFraction - 0.35) < 0.0001)

        let overflow = MediaTransferProgress(phase: .downloading, completedCount: 12, totalCount: 10, currentItemFraction: 2.0, detailText: "")
        #expect(overflow.overallFraction == 1.0)
    }
}

extension MediaTransferAndStorageTests {
    @Test func transferIsMonotonicAcrossPipelineRetriesAndAdditionalSelections() {
        var ledger = MediaTransferLedger()
        let a = UUID(), b = UUID(), c = UUID()
        ledger.enqueue(a, paired: true)
        ledger.enqueue(b, paired: true)
        ledger.imported(a, uploads: ["photo"])
        #expect(ledger.fraction == 0.25)
        ledger.update("photo", 1)
        #expect(ledger.fraction == 0.5)
        ledger.enqueue(c, paired: true)
        #expect(ledger.fraction == 0.5)
        ledger.imported(b, uploads: ["video", "poster"])
        ledger.update("video", 0.9)
        let high = ledger.fraction
        ledger.update("video", 0.1)
        #expect(ledger.fraction == high)
        ledger.update("poster", 1)
        ledger.imported(c, uploads: [])
        ledger.update("video", 1)
        #expect(ledger.fraction == 0.999)
        #expect(Int(ledger.fraction * 100) == 99)
    }

    @Test func localOnlyAndUploadOnlyProgress() {
        var local = MediaTransferLedger()
        let id = UUID()
        local.enqueue(id, paired: false)
        local.imported(id, uploads: [])
        #expect(local.fraction == 0.999)
        var upload = MediaTransferLedger()
        upload.reserve("a")
        upload.reserve("b")
        upload.update("a", 1)
        upload.update("a", 1)
        #expect(upload.fraction == 0.5)
    }

    @Test func streamingByteHashIsIdenticalInMemoryOnDiskAndDuringOriginalLookup() throws {
        let data = Data((0..<65001).map { UInt8(truncatingIfNeeded: $0) })
        for input in [ResourceBytes(keepBytes: false), ResourceBytes(keepBytes: true),
                      ResourceBytes(keepBytes: true, memoryLimit: 4096)] {
            for start in stride(from: 0, to: data.count, by: 997) {
                input.append(data.subdata(in: start..<min(data.count, start + 997)))
            }
            let expected = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            #expect(try input.finish() == expected)
            let bytes = try input.bytes()
            #expect(bytes.isEmpty || bytes == data)
        }
    }

    @Test func photoFormatReplacementAndThumbnailContract() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PairAssetStore(directory: dir)
        let id = UUID()
        let jpeg = try makeSolidJPEG(width: 230, height: 150, color: .blue)
        try store.saveData(jpeg, kind: .dayPhoto, id: id)
        let jpgURL = store.fileURL(kind: .dayPhoto, id: id)
        #expect(jpgURL.pathExtension == "jpg")
        let result = try #require(PhotoMetadataProcessor.processDayPhoto(from: jpeg))
        let preview = try #require(result.thumbnail)
        #expect(preview.count <= 48 * 1024 - 64)
        let source = try #require(CGImageSourceCreateWithData(result.imageData as CFData, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        #expect(properties?[kCGImagePropertyGPSDictionary] == nil)
        let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        #expect(exif?[kCGImagePropertyExifDateTimeOriginal] == nil)
        try store.saveData(result.imageData, kind: .dayPhoto, id: id)
        let url = store.fileURL(kind: .dayPhoto, id: id)
        let heic = CGImageSourceGetType(source) as String? == UTType.heic.identifier
        #expect(url.pathExtension == (heic ? "heic" : "jpg"))
        if heic { #expect(!FileManager.default.fileExists(atPath: jpgURL.path)) }
        #expect(!store.hasThumbnail(id))
        try store.saveData(Data("full-a".utf8), kind: .dayPhoto, id: id)
        #expect(store.fileURL(kind: .dayPhoto, id: id) == jpgURL)
        if heic { #expect(!FileManager.default.fileExists(atPath: url.path)) }
    }

    @Test func evictionRequiresSyncAndThumbnailAndRespectsPinsAcrossReload() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PairAssetStore(directory: dir)
        let id = UUID(), invalid = UUID()
        let data = try makeSolidJPEG(width: 200, height: 100, color: .red)
        let generation = store.generation
        try store.saveData(data, kind: .dayPhoto, id: id)
        try store.saveData(Data([1]), kind: .dayPhoto, id: invalid)
        store.markSynced(.dayPhoto, invalid)
        func trim() -> [UUID] { store.trim(.dayPhoto, ids: [id, invalid], generation: generation, limit: 0) }
        #expect(trim().isEmpty)
        store.markSynced(.dayPhoto, id)
        let url = store.fileURL(kind: .dayPhoto, id: id)
        #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        withExtendedLifetime(store.pin(.dayPhoto, id)) { #expect(trim().isEmpty) }
        #expect(trim() == [id])
        #expect(store.hasThumbnail(id))
        #expect(store.exists(kind: .dayPhoto, id: invalid))
        let reloaded = PairAssetStore(directory: dir)
        #expect(reloaded.wasEvicted(.dayPhoto, id))
        #expect(!reloaded.exists(kind: .dayPhoto, id: id))
        try reloaded.saveData(data, kind: .dayPhoto, id: id)
        #expect(!reloaded.wasEvicted(.dayPhoto, id))
        reloaded.markSynced(.dayPhoto, id)
        reloaded.resetSync()
        #expect(try reloaded.fileURL(kind: .dayPhoto, id: id).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true)
        #expect(trim().isEmpty)
    }

    @Test func videoMovePreservesBytesAndLRUOrder() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PairAssetStore(directory: dir)
        let a = UUID(), b = UUID()
        for id in [a, b] {
            let file = dir.appendingPathComponent("temporary.mp4")
            try Data([1, 2, 3]).write(to: file)
            try store.moveVideo(from: file, id: id)
            #expect(!FileManager.default.fileExists(atPath: file.path))
            #expect(store.loadData(kind: .dayVideo, id: id) == Data([1, 2, 3]))
            store.markSynced(.dayVideo, id)
        }
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: store.fileURL(kind: .dayVideo, id: a).path)
        #expect(store.trim(.dayVideo, ids: [a, b], generation: store.generation, limit: 3) == [a])
        #expect(store.exists(kind: .dayVideo, id: b))
        let generation = store.generation
        store.resetSync()
        #expect(store.trim(.dayVideo, ids: [b], generation: generation, limit: 0).isEmpty)
    }

    @Test func videoBudgetReservesAudioAndMuxHeadroom() {
        for duration in [15.0, 100.0, 350.0, 900.0] {
            let budget = DayVideoEncoder.Budget(duration: duration, sound: true)
            #expect(Double(budget.video + budget.audio) * duration / 8 < Double(DayVideoEncoder.limit))
            #expect(DayVideoEncoder.Budget(duration: duration, sound: false).audio == 0)
        }
        #expect(DayVideoEncoder.Budget(duration: 900, sound: true).longEdge == 640)
    }

    @Test func checkpointMigratesLegacyStateAndPreservesConcurrentSuccesses() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["legacy"], forKey: "uploads")
        let cp = UploadCheckpoint(defaults: defaults, key: "uploads")
        DispatchQueue.concurrentPerform(iterations: 100) { cp.insert("item-\($0)") }
        #expect(cp.count == 101)
        cp.remove("legacy")
        cp.invalidate()
        cp.insert("late")
        let reload = UploadCheckpoint(defaults: defaults, key: "uploads")
        #expect(reload.count == 100)
        #expect(!reload.contains("legacy"))
        #expect(!reload.contains("late"))
    }
}

extension MediaTransferAndStorageTests {
    @Test func silentPortraitVariableFrameRateVideoProducesPlayableMP4() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("portrait.mp4")
        let writer = try AVAssetWriter(outputURL: source, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
        input.transform = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 180, ty: 0)
        writer.add(input)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180,
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        try #require(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let pool = try #require(adaptor.pixelBufferPool)
        for frame in [0, 1, 3, 6, 9, 10, 12, 15] {
            for _ in 0..<200 where !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            try #require(input.isReadyForMoreMediaData)
            var raw: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &raw)
            let buffer = try #require(raw)
            CVPixelBufferLockBaseAddress(buffer, [])
            if let pixels = CVPixelBufferGetBaseAddress(buffer) {
                memset(pixels, 90, CVPixelBufferGetBytesPerRow(buffer) * CVPixelBufferGetHeight(buffer))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            try #require(adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 30)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        try #require(writer.status == .completed)
        let processed = try await PhotoMetadataProcessor.processDayVideo(from: source)
        let video = try #require(processed)
        defer { try? FileManager.default.removeItem(at: video.file) }
        let bytes = try #require(try video.file.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(bytes > 0 && bytes <= DayVideoEncoder.limit)
        let asset = AVURLAsset(url: video.file)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try #require(tracks.first)
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let display = size.applying(transform)
        #expect(abs(display.height) > abs(display.width))
        let duration = try await asset.load(.duration)
        #expect(abs(duration.seconds - video.durationSeconds) < 0.2)
        #expect(UIImage(data: video.thumbnailJPEGData) != nil)

        let fallback = dir.appendingPathComponent("fallback.mp4")
        let exported = try await DayVideoEncoder.exportFallback(AVURLAsset(url: source), to: fallback, progress: nil)
        try #require(exported)
        let fallbackDuration = try await AVURLAsset(url: fallback).load(.duration)
        #expect(DayVideoEncoder.coversSourceDuration(fallbackDuration.seconds, source: video.durationSeconds))
        let fallbackSize = try #require(try fallback.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        #expect(fallbackSize > 0 && fallbackSize <= DayVideoEncoder.limit)
    }
}

extension MediaTransferAndStorageTests {
    @Test func callerOwnedMovieSurvivesResourceReaderDeallocation() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("input.mov")
        let payload = Data("movie source".utf8)
        weak var released: ResourceBytes?
        do {
            let input = ResourceBytes(keepBytes: true, file: file)
            released = input
            input.append(payload)
            _ = try input.finish()
        }
        #expect(released == nil)
        #expect(try Data(contentsOf: file) == payload)
    }

    @Test func fallbackUsesHighestQualityWithinBudgetAndRejectsTruncatedVideo() {
        let mib = Int64(1024 * 1024)
        #expect(DayVideoEncoder.preferredPresetIndex(estimates: [40 * mib, 20 * mib, 10 * mib]) == 0)
        #expect(DayVideoEncoder.preferredPresetIndex(estimates: [48 * mib, 38 * mib, 19 * mib]) == 1)
        #expect(DayVideoEncoder.preferredPresetIndex(estimates: [0, 60 * mib, 30 * mib]) == 2)
        #expect(DayVideoEncoder.preferredPresetIndex(estimates: [0, 0]) == 1)
        #expect(DayVideoEncoder.preferredPresetIndex(estimates: []) == nil)
        #expect(!DayVideoEncoder.coversSourceDuration(30, source: 75))
        #expect(!DayVideoEncoder.coversSourceDuration(.nan, source: 75))
        #expect(DayVideoEncoder.coversSourceDuration(74.97, source: 75))
    }

    @Test func readerRequestsInterleavedStereoPCMForAAC() {
        let settings = DayVideoEncoder.pcmSettings
        #expect(settings[AVFormatIDKey] as? AudioFormatID == kAudioFormatLinearPCM)
        #expect(settings[AVNumberOfChannelsKey] as? Int == 2)
        #expect(settings[AVSampleRateKey] as? Int == 44100)
        #expect(settings[AVLinearPCMBitDepthKey] as? Int == 16)
        #expect(settings[AVLinearPCMIsFloatKey] as? Bool == false)
        #expect(settings[AVLinearPCMIsBigEndianKey] as? Bool == false)
        #expect(settings[AVLinearPCMIsNonInterleaved] as? Bool == false)
    }

    @MainActor @Test func repeatedUploadWakesCoalesceAndSurviveCompletionRaces() async {
        let signal = UploadWake()
        #expect(signal.takePending())
        #expect(!signal.takePending())
        for _ in 0..<10 {
            signal.notify()
            signal.notify()
            await signal.wait()
            #expect(signal.takePending())
            #expect(!signal.takePending())
            let waiting = Task { await signal.wait() }
            await Task.yield()
            signal.notify()
            // The upload batch may complete before the waiter task returns.
            #expect(signal.takePending())
            await waiting.value
            #expect(!signal.takePending())
        }
        let last = Task { await signal.wait() }
        await Task.yield()
        last.cancel()
        await last.value
        signal.finish()
        signal.notify()
        await signal.wait()
        #expect(!signal.takePending())
    }

    @Test func deferredImportSwitchesImmediatelyToUploadThenDropsFailedSessionWeights() {
        var ledger = MediaTransferLedger()
        let imported = UUID()
        ledger.enqueue(imported, paired: true)
        ledger.enqueue(UUID(), paired: true)
        ledger.imported(imported, uploads: ["first"])
        ledger.update("first", 0.5)
        let before = ledger.progress(importing: true, paired: true)
        let after = ledger.progress(importing: false, paired: true)
        #expect(before.phase == .importing)
        #expect(after.phase == .uploading)
        #expect(before.overallFraction == after.overallFraction)
        ledger.reset()
        #expect(ledger.isEmpty)
        #expect(ledger.fraction == 0)
        let next = UUID()
        ledger.enqueue(next, paired: true)
        ledger.imported(next, uploads: ["next"])
        ledger.update("first", 1)
        #expect(ledger.fraction == 0.5)
    }

    @Test func unpairPurgesOnlySelectedThumbnailAndEvictionMarkers() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = PairAssetStore(directory: dir)
        let photo = UUID(), video = UUID(), unrelated = UUID()
        let jpeg = try makeSolidJPEG(width: 100, height: 80, color: .orange)
        for id in [photo, unrelated] {
            try store.saveData(jpeg, kind: .dayPhoto, id: id)
            store.markSynced(.dayPhoto, id)
        }
        try store.saveData(Data([1]), kind: .dayVideo, id: video)
        store.markSynced(.dayVideo, video)
        #expect(store.trim(.dayPhoto, ids: [photo, unrelated], generation: store.generation, limit: 0).count == 2)
        #expect(store.trim(.dayVideo, ids: [video], generation: store.generation, limit: 0) == [video])
        #expect(store.wasEvicted(.dayPhoto, photo))
        #expect(store.wasEvicted(.dayVideo, video))
        store.deleteThumbnails([photo, video], clearingEvictions: true)
        #expect(!store.wasEvicted(.dayPhoto, photo))
        #expect(!store.wasEvicted(.dayVideo, video))
        #expect(!store.hasThumbnail(photo))
        #expect(store.wasEvicted(.dayPhoto, unrelated))
        #expect(store.hasThumbnail(unrelated))
    }

    @Test func malformedAndOversizedPreviewsAreRegeneratedBeforeUpload() throws {
        let config = PairingPayloadCodec.makePairingBundle().localConfiguration
        let id = UUID()
        let jpeg = try makeSolidJPEG(width: 300, height: 260, color: .orange)
        let small = try makeSolidJPEG(width: 40, height: 30, color: .blue)
        // A valid JPEG with a large comment fits before encryption but not after.
        var padded = small
        let length = 48 * 1024 - small.count - 2
        var comment = Data([0xff, 0xfe, UInt8(length >> 8), UInt8(length & 255)])
        comment.append(Data(repeating: 65, count: length - 2))
        padded.insert(contentsOf: comment, at: 2)
        #expect(UIImage(data: padded) != nil)
        #expect(padded.count == 48 * 1024)
        let valid = try #require(try CloudKitPairSpace.encryptedPreview(cached: small, original: Data(), id: id, config: config))
        #expect(try PairSpaceCrypto.decryptThumbnailData(valid, kind: .dayPhoto, assetID: id, using: config) == small)
        for invalid in [Data("broken".utf8), padded] {
            let encrypted = try #require(try CloudKitPairSpace.encryptedPreview(cached: invalid, original: jpeg, id: id, config: config))
            #expect(encrypted.count <= 48 * 1024)
            let replacement = try PairSpaceCrypto.decryptThumbnailData(encrypted, kind: .dayPhoto, assetID: id, using: config)
            #expect(replacement != invalid)
            #expect(UIImage(data: replacement) != nil)
        }
    }
}

extension MediaTransferAndStorageTests {
    @Test func readerConvertsFourChannel48kHzToStereo44kHz() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("four-channel.caf")
        let layout = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_Quadraphonic))
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channelLayout: layout)
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let samples = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
        samples.frameLength = 4800
        let channels = try #require(samples.floatChannelData)
        for i in 0..<4 { channels[i].update(repeating: 0.05, count: 4800) }
        try file.write(from: samples)
        file.close()
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let track = try #require(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: DayVideoEncoder.pcmSettings)
        try #require(reader.canAdd(output))
        reader.add(output)
        try #require(reader.startReading())
        defer { reader.cancelReading() }
        let sample = try #require(output.copyNextSampleBuffer())
        let description = try #require(sample.formatDescription)
        let pcm = try #require(CMAudioFormatDescriptionGetStreamBasicDescription(description)).pointee
        #expect(pcm.mChannelsPerFrame == 2)
        #expect(pcm.mSampleRate == 44_100)
        #expect(pcm.mBitsPerChannel == 16)
    }
}
