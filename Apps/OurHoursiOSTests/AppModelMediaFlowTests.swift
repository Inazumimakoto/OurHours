import CoreGraphics
import Foundation
import OurHoursCore
import Testing
import UIKit
@testable import OurHoursiOS

@MainActor
struct AppModelMediaFlowTests {
    private func makeIsolatedModel(initialPhotos: [DayPhotoAttachment] = []) throws -> (model: AppModel, assetStore: PairAssetStore, cleanup: () -> Void) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("OurHoursAppModelTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let suiteName = "OurHoursAppModelTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!

        let configStore = PairConfigStore(
            secretStorage: InMemorySecretStorage(),
            pendingPurgeStorage: InMemorySecretStorage(),
            userDefaults: defaults
        )
        let engine = OurHoursBLEEngine(
            configStore: configStore,
            logStore: EncounterLogStore(directory: dir),
            enableStateRestoration: false
        )
        let journalStore = JournalStore(directory: dir)
        if !initialPhotos.isEmpty {
            try journalStore.addDayPhotos(initialPhotos)
        }
        let peerSyncStore = PartnerSyncStore(directory: dir)
        let locationStore = LocationTimelineStore(directory: dir)
        let assetStore = PairAssetStore(directory: dir)

        let model = AppModel(
            engine: engine,
            journalStore: journalStore,
            peerSyncStore: peerSyncStore,
            locationStore: locationStore,
            locationMonitor: ScreenshotLocationMonitor(),
            userDefaults: defaults,
            assetStore: assetStore
        )
        return (model, assetStore, {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: dir)
        })
    }

    private func makeSolidJPEG(width: Int, height: Int, color: UIColor) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        let image = renderer.image { ctx in
            color.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        return try #require(image.jpegData(compressionQuality: 0.95))
    }

    private func dominantRGB(of image: UIImage) throws -> (r: UInt8, g: UInt8, b: UInt8) {
        let cg = try #require(image.cgImage)
        var pixel = [UInt8](repeating: 0, count: 4)
        let ctx = try #require(CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (pixel[0], pixel[1], pixel[2])
    }

    @Test func thumbnailDisplaysFirstThenUpgradesToFullPhotoWhenOriginalArrives() async throws {
        let (model, assetStore, cleanup) = try makeIsolatedModel()
        defer { cleanup() }

        let photoID = UUID()
        let attachment = DayPhotoAttachment(id: photoID, dayKey: "2026-12-15", mediaKind: .photo)

        // 1. Only lightweight RED thumbnail has arrived so far.
        let redThumbData = try makeSolidJPEG(width: 240, height: 240, color: .red)
        try assetStore.saveThumbnail(redThumbData, id: photoID)

        #expect(!assetStore.exists(kind: .dayPhoto, id: photoID))
        let thumbShown = try #require(model.dayMediaThumbnail(for: attachment))
        let thumbRGB = try dominantRGB(of: thumbShown)
        #expect(thumbRGB.r > 200 && thumbRGB.b < 60)

        let asyncThumb = try #require(await model.dayThumbnailImage(id: photoID, maxPixelSize: 300))
        let asyncThumbRGB = try dominantRGB(of: asyncThumb)
        #expect(asyncThumbRGB.r > 200 && asyncThumbRGB.b < 60)

        // 2. Full-resolution BLUE photo arrives -> replaces thumbnail & invalidates caches.
        let blueFullData = try makeSolidJPEG(width: 1200, height: 1200, color: .blue)
        try assetStore.saveData(blueFullData, kind: .dayPhoto, id: photoID)
        assetStore.deleteThumbnail(photoID)
        model.invalidateImage(photoID)

        #expect(assetStore.exists(kind: .dayPhoto, id: photoID))
        #expect(!assetStore.hasThumbnail(photoID))

        let upgradedListImage = try #require(model.dayMediaThumbnail(for: attachment))
        let upgradedListRGB = try dominantRGB(of: upgradedListImage)
        #expect(upgradedListRGB.b > 200 && upgradedListRGB.r < 60)

        let upgradedFullImage = try #require(model.dayPhotoImage(id: photoID))
        let upgradedFullRGB = try dominantRGB(of: upgradedFullImage)
        #expect(upgradedFullRGB.b > 200 && upgradedFullRGB.r < 60)

        let upgradedAsyncThumb = try #require(await model.dayThumbnailImage(id: photoID, maxPixelSize: 300))
        let upgradedAsyncRGB = try dominantRGB(of: upgradedAsyncThumb)
        #expect(upgradedAsyncRGB.b > 200 && upgradedAsyncRGB.r < 60)
    }

    @Test func dayVideoURLIsNilUntilDownloadedAndReturnsFileURLOnceSaved() throws {
        let (model, assetStore, cleanup) = try makeIsolatedModel()
        defer { cleanup() }

        let videoID = UUID()
        #expect(model.dayVideoURL(id: videoID) == nil)

        try assetStore.saveData(Data("fake-mp4".utf8), kind: .dayVideo, id: videoID)
        let url = try #require(model.dayVideoURL(id: videoID))
        #expect(url == assetStore.fileURL(kind: .dayVideo, id: videoID))
    }

    @Test func deletingPhotoClearsFullAssetThumbnailAndMemoryCaches() throws {
        let photoID = UUID()
        let attachment = DayPhotoAttachment(id: photoID, dayKey: "2026-12-15", mediaKind: .photo)
        let (model, assetStore, cleanup) = try makeIsolatedModel(initialPhotos: [attachment])
        defer { cleanup() }

        try assetStore.saveThumbnail(try makeSolidJPEG(width: 200, height: 200, color: .green), id: photoID)
        try assetStore.saveData(try makeSolidJPEG(width: 800, height: 800, color: .green), kind: .dayPhoto, id: photoID)

        // Populate memory caches via getters.
        #expect(model.dayMediaThumbnail(for: attachment) != nil)
        #expect(model.dayPhotoImage(id: photoID) != nil)

        // Delete through AppModel.
        model.deleteDayPhoto(id: photoID)

        #expect(!assetStore.exists(kind: .dayPhoto, id: photoID))
        #expect(!assetStore.hasThumbnail(photoID))
        #expect(model.dayMediaThumbnail(for: attachment) == nil)
        #expect(model.dayPhotoImage(id: photoID) == nil)
    }
}

extension AppModelMediaFlowTests {
    @Test func evictedPhotoKeepsPreviewAndFailedDemandLoadDoesNotStartPrefetchLoop() async throws {
        let photo = DayPhotoAttachment(id: UUID(), dayKey: "2026-12-15", mediaKind: .photo)
        let (model, store, cleanup) = try makeIsolatedModel(initialPhotos: [photo])
        defer { cleanup() }
        try store.saveData(try makeSolidJPEG(width: 500, height: 500, color: .red), kind: .dayPhoto, id: photo.id)
        store.markSynced(.dayPhoto, photo.id)
        let generation = store.generation
        withExtendedLifetime(model.pinMedia(photo)) {
            #expect(store.trim(.dayPhoto, ids: [photo.id], generation: generation, limit: 0).isEmpty)
        }
        #expect(store.trim(.dayPhoto, ids: [photo.id], generation: generation, limit: 0) == [photo.id])
        #expect(model.dayMediaThumbnail(for: photo) != nil)
        #expect(await model.dayThumbnailImage(id: photo.id, maxPixelSize: 128) != nil)
        do {
            _ = try await model.originalFile(for: photo)
            Issue.record("An offline preview must not be returned as the full file")
        } catch {
            #expect(store.wasEvicted(.dayPhoto, photo.id))
            #expect(!store.needsAutomaticDownload(.dayPhoto, photo.id))
        }
        try store.saveData(try makeSolidJPEG(width: 500, height: 500, color: .blue), kind: .dayPhoto, id: photo.id)
        let url = try await model.exportFile(for: photo)
        #expect(url == store.fileURL(kind: .dayPhoto, id: photo.id))
        #expect(!store.wasEvicted(.dayPhoto, photo.id))
    }
}

extension AppModelMediaFlowTests {
    @Test func slidingWindowPublishesNewPhotosWhileFirstPhotoAndMovieAreBlocked() async throws {
        let entries = ["slow", "a", "b", "c", "d", "movie"].map {
            MediaImportEntry(assetID: $0, destination: MediaImportDestination())
        }
        let (gate, signal) = AsyncStream<Void>.makeStream()
        let (videoGate, videoSignal) = AsyncStream<Void>.makeStream()
        let timeout = Task {
            try? await Task.sleep(for: .seconds(3))
            signal.finish()
            videoSignal.finish()
        }
        defer { timeout.cancel() }
        var completed: [String] = []
        try await AppModel.runPreparationWindow(entries, videos: ["movie"]) { entry in
            if entry.assetID == "slow" { for await _ in gate {} }
            if entry.assetID == "movie" { for await _ in videoGate {} }
            return .missing
        } consume: { entry, _ in
            completed.append(entry.assetID)
            if entry.assetID == "d" {
                #expect(!completed.contains("slow"))
                #expect(!completed.contains("movie"))
                signal.finish()
                videoSignal.finish()
            }
        }
        #expect(Set(completed) == Set(entries.map(\.assetID)))
    }

    @Test func cancellingPreparationStopsDelivery() async {
        let entries = (0..<12).map { MediaImportEntry(assetID: String($0), destination: .init()) }
        var delivered = 0
        let task = Task {
            try await AppModel.runPreparationWindow(entries, videos: []) { _ in
                try? await Task.sleep(for: .seconds(2))
                return .retry
            } consume: { _, _ in delivered += 1 }
        }
        task.cancel()
        do {
            try await task.value
            Issue.record("Expected cancellation")
        } catch { #expect(error is CancellationError) }
        #expect(delivered == 0)
    }
}
