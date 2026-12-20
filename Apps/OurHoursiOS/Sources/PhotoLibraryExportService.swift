import CoreLocation
import OurHoursCore
@preconcurrency import Photos
import SwiftUI
import Synchronization

enum LibraryExportError: LocalizedError {
    case permission, limited, albumAccess, album, changedPair
    var errorDescription: String? {
        switch self {
        case .permission: OHText("設定で写真へのアクセスを許可してください。", "請前往「設定」允許取用照片。")
        case .limited: OHText("以前保存した写真を確認できません。写真へのアクセス範囲を広げてください。", "無法確認之前儲存的照片，請允許取用更多照片。")
        case .albumAccess: OHText("旅行アルバムを同期するには、設定で写真へのフルアクセスを許可してください。", "若要同步旅行相簿，請前往「設定」允許完整取用照片。")
        case .album: OHText("写真アプリのアルバムを更新できませんでした。", "無法更新「照片」App 中的相簿。")
        case .changedPair: OHText("ペアが変更されたため保存を終了しました。", "配對已變更，已停止儲存。")
        }
    }
}

private enum PhotoLibraryExportService {
    struct Difference {
        let pending: [DayPhotoAttachment]
        let existing: [UUID: PHAsset]
        let album: PHAssetCollection?
    }

    static func difference(_ photos: [DayPhotoAttachment], index: LocalPhotoLibraryIndex, planID: UUID?) -> Difference {
        let album = planID.flatMap { index.albums[$0] }.flatMap {
            PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [$0], options: nil).firstObject
        }
        let identifiers = Set(photos.flatMap { index.assets[$0.id] ?? [] })
        let found = PHAsset.fetchAssets(withLocalIdentifiers: Array(identifiers), options: nil)
        var assets: [String: PHAsset] = [:]
        found.enumerateObjects { asset, _, _ in assets[asset.localIdentifier] = asset }
        var members = Set<String>()
        if let album {
            PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { asset, _, _ in members.insert(asset.localIdentifier) }
        }
        var existing: [UUID: PHAsset] = [:]
        var pending: [DayPhotoAttachment] = []
        for photo in photos {
            let ids = index.assets[photo.id] ?? []
            existing[photo.id] = ids.compactMap { assets[$0] }.first
            if planID == nil ? existing[photo.id] == nil : members.isDisjoint(with: ids) { pending.append(photo) }
        }
        return Difference(pending: pending, existing: existing, album: album)
    }

    @MainActor static func album(for plan: PairPlanEvent, model: AppModel, scope: String) async throws -> PHAssetCollection {
        let index = try model.photoLibraryStore.read(scope)
        let folders = PHCollection.fetchTopLevelUserCollections(with: nil)
        let root = folders.objects(at: IndexSet(integersIn: 0..<folders.count)).compactMap { $0 as? PHCollectionList }
        var folder = root.first { $0.localIdentifier == index.folderID } ?? root.first { $0.localizedTitle == "OurHours" }
        if folder == nil {
            let receipt = Mutex<String?>(nil)
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                let request = PHCollectionListChangeRequest.creationRequestForCollectionList(withTitle: "OurHours")
                receipt.withLock { $0 = request.placeholderForCreatedCollectionList.localIdentifier }
            }
            guard let id = receipt.withLock({ $0 }) else { throw LibraryExportError.album }
            folder = PHCollectionList.fetchCollectionLists(withLocalIdentifiers: [id], options: nil).firstObject
        }
        guard let folder, folder.canPerform(.addContent) else { throw LibraryExportError.album }
        try model.photoLibraryStore.update(scope) { $0.folderID = folder.localIdentifier }
        let children = PHCollection.fetchCollections(in: folder, options: nil)
        let albums = children.objects(at: IndexSet(integersIn: 0..<children.count)).compactMap { $0 as? PHAssetCollection }
        if let id = index.albums[plan.id],
           let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject {
            let move = !albums.contains { $0.localIdentifier == id }
            let rename = album.localizedTitle != plan.title
            if move || rename {
                try await PHPhotoLibrary.shared().performChanges { @Sendable in
                    if move { PHCollectionListChangeRequest(for: folder)?.addChildCollections([album] as NSArray) }
                    if rename { PHAssetCollectionChangeRequest(for: album)?.title = plan.title }
                }
            }
            return album
        }
        let id = try await create(for: plan.id, album: true, model: model, scope: scope) {
            guard let parent = PHCollectionListChangeRequest(for: folder) else { return nil }
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: plan.title)
            let placeholder = request.placeholderForCreatedAssetCollection
            parent.addChildCollections([placeholder] as NSArray)
            return placeholder.localIdentifier
        }
        guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else {
            throw LibraryExportError.album
        }
        return album
    }

    @MainActor private static func create(for key: UUID, album: Bool, model: AppModel, scope: String,
                                          changes: @escaping @Sendable () -> String?) async throws -> String {
        let file = try model.photoLibraryStore.receiptURL(scope, id: key, album: album)
        let result = Mutex<(String?, (any Error)?)>((nil, nil))
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                guard let id = changes() else { return }
                let receipt = MediaImportQueueStore.ExportReceipt(attachment: key, identifier: id, album: album)
                do {
                    try JSONEncoder().encode(receipt).write(to: file, options: .atomic)
                    result.withLock { $0 = (id, nil) }
                } catch { result.withLock { $0 = (id, error) } }
            }
        } catch {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            throw error
        }
        let (identifier, receiptError) = result.withLock { $0 }
        guard let identifier else { throw LibraryExportError.album }
        try model.photoLibraryStore.update(scope) {
            if album { $0.albums[key] = identifier }
            else { $0.assets[key, default: []].insert(identifier) }
        }
        if let receiptError { throw receiptError }
        try FileManager.default.removeItem(at: file)
        return identifier
    }

    private static func original(for photo: DayPhotoAttachment) async -> PHAsset? {
        guard let date = photo.capturedAt else { return nil }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@",
                                        date.addingTimeInterval(-2) as NSDate, date.addingTimeInterval(2) as NSDate)
        let found = PHAsset.fetchAssets(with: photo.mediaKind == .video ? .video : .image, options: options)
        let candidates = found.objects(at: IndexSet(integersIn: 0..<found.count)).filter { asset in
            if photo.mediaKind == .video, let expectedDuration = photo.durationSeconds,
               abs(asset.duration - expectedDuration) > 1.5 {
                return false
            }
            guard let coord = photo.coordinate else { return true }
            guard let location = asset.location else { return false }
            return location.distance(from: CLLocation(latitude: coord.latitude, longitude: coord.longitude)) <= 100
        }
        guard !candidates.isEmpty else { return nil }
        if let fingerprint = photo.contentFingerprint {
            for asset in candidates {
                guard let resource = MediaPreparation.resource(for: asset) else { continue }
                do {
                    if try await ResourceBytes(keepBytes: false).read(resource, network: false) == fingerprint {
                        return asset
                    }
                } catch {
                    continue
                }
            }
            return nil
        }
        // Without a fingerprint or known author, never guess by timestamp alone.
        guard photo.authorRole != nil else { return nil }
        return candidates.count == 1 ? candidates.first : nil
    }

    @MainActor static func export(_ photos: [DayPhotoAttachment], plan: PairPlanEvent?, model: AppModel,
                                  scope: String, progress: (Int, Int) -> Void) async throws -> String {
        let auth = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard auth == .authorized || auth == .limited else { throw LibraryExportError.permission }
        guard model.mediaScope == scope else { throw LibraryExportError.changedPair }
        if plan != nil && auth != .authorized { throw LibraryExportError.albumAccess }
        let unverified = try model.photoLibraryStore.recoverExport(scope)
        let album: PHAssetCollection?
        if let plan { album = try await self.album(for: plan, model: model, scope: scope) } else { album = nil }
        let index = try model.photoLibraryStore.read(scope)
        let diff = difference(photos, index: index, planID: plan?.id)
        var completed = 0
        var missingOriginal = 0
        var failed = 0
        var inaccessible = 0
        func checkAccess() throws {
            try Task.checkCancellation()
            guard model.mediaScope == scope else { throw LibraryExportError.changedPair }
            let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
            guard status == .authorized || status == .limited else { throw LibraryExportError.permission }
            if plan != nil && status != .authorized { throw LibraryExportError.albumAccess }
        }
        for (offset, photo) in diff.pending.enumerated() {
            try checkAccess()
            progress(offset, diff.pending.count)
            do {
                var asset = diff.existing[photo.id]
                if asset == nil, photo.authorRole == nil || photo.authorRole == model.snapshot.pairConfiguration?.localRole {
                    asset = await original(for: photo)
                    if let asset {
                        try model.photoLibraryStore.update(scope) { $0.assets[photo.id, default: []].insert(asset.localIdentifier) }
                    } else if plan != nil {
                        missingOriginal += 1
                        continue
                    }
                }
                if let asset {
                    if let album {
                        guard album.canPerform(.addContent) else { throw LibraryExportError.album }
                        try await PHPhotoLibrary.shared().performChanges { @Sendable in
                            PHAssetCollectionChangeRequest(for: album)?.addAssets([asset] as NSArray)
                        }
                    }
                } else {
                    if unverified.contains(photo.id) || (auth == .limited && !(index.assets[photo.id] ?? []).isEmpty) {
                        inaccessible += 1
                        continue
                    }
                    let lease = model.pinMedia(photo)
                    defer { withExtendedLifetime(lease) {} }
                    let file = try await model.exportFile(for: photo)
                    try checkAccess()
                    _ = try await create(for: photo.id, album: false, model: model, scope: scope) {
                        let request = PHAssetCreationRequest.forAsset()
                        request.addResource(with: photo.mediaKind == .video ? .video : .photo, fileURL: file, options: nil)
                        request.creationDate = photo.capturedAt
                        request.location = photo.coordinate.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
                        guard let placeholder = request.placeholderForCreatedAsset else { return nil }
                        if let album { PHAssetCollectionChangeRequest(for: album)?.addAssets([placeholder] as NSArray) }
                        return placeholder.localIdentifier
                    }
                }
                completed += 1
                model.libraryRevision += 1
            } catch {
                try checkAccess()
                if error is CancellationError { throw error }
                failed += 1
            }
        }
        try checkAccess()
        var message = diff.pending.isEmpty ? OHText("すべて保存済みです。", "已全部儲存。") : OHText("\(completed)件を写真アプリに同期しました。", "已將 \(completed) 個項目同步至「照片」App。")
        if missingOriginal > 0 { message += OHText(" 原本を特定できなかった写真・動画\(missingOriginal)件はスキップしました。個別に保存できます。", " 找不到原始檔，已略過 \(missingOriginal) 個項目。你可以個別儲存。") }
        if inaccessible > 0 { message += OHText(" アクセス範囲外の\(inaccessible)件は未確認です。設定で写真へのフルアクセスを許可してください。", " 有 \(inaccessible) 個項目因權限不足而無法確認。請前往「設定」允許完整取用照片。") }
        if failed > 0 { message += OHText(" 取得・保存できなかった項目が\(failed)件あります。", " 有 \(failed) 個項目無法取得或儲存。") }
        return message
    }
}

struct PhotoLibraryExportButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    let photos: [DayPhotoAttachment]
    var plan: PairPlanEvent?
    var partnersOnly = false
    @State private var count: Int?
    @State private var confirming = false
    @State private var confirmedPhotos: [DayPhotoAttachment] = []
    @State private var message: String?
    @State private var progress: String?

    private var candidates: [DayPhotoAttachment] {
        guard partnersOnly else { return photos }
        guard let role = model.snapshot.pairConfiguration?.localRole else { return [] }
        return photos.filter { $0.authorRole == role.opposite }
    }
    var body: some View {
        Button {
            let scope = model.mediaScope
            Task {
                if partnersOnly {
                    let auth = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                    guard auth == .authorized || auth == .limited else { message = LibraryExportError.permission.localizedDescription; return }
                    guard scope == model.mediaScope else { return }
                    do {
                        confirmedPhotos = try pending()
                        count = confirmedPhotos.count
                        if confirmedPhotos.isEmpty { message = OHText("パートナーの写真・動画は保存済みです。", "已儲存另一半的照片和影片。") }
                        else { confirming = true }
                    } catch { message = error.localizedDescription }
                } else { await run(candidates) }
            }
        } label: {
            Label(progress ?? (partnersOnly ? OHText("パートナーの未保存写真を保存", "儲存對方分享的新照片與影片") : OHText("写真アプリへ取り込む", "匯入「照片」App"))
                  + (count.map { OHText("（\($0)件）", "（\($0) 個項目）") } ?? ""), systemImage: "square.and.arrow.down")
                .font(FoamFont.bold(13, relativeTo: .caption))
        }
        .disabled(model.exportingMedia || candidates.isEmpty)
        .confirmationDialog(OHText("\(confirmedPhotos.count)件の写真・動画を保存しますか？", "要將這 \(confirmedPhotos.count) 個項目儲存到「照片」嗎？"), isPresented: $confirming, titleVisibility: .visible) {
            Button(OHText("保存する", "儲存")) { Task { await run(confirmedPhotos) } }
        }
        .alert(OHText("写真アプリへの取り込み", "匯入「照片」App"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button(OHText("閉じる", "關閉")) {}
        } message: { Text(message ?? "") }
        .task(id: photos.map(\.id)) { refresh() }
        .onChange(of: model.libraryRevision) { refresh() }
        .onChange(of: phase) { if phase == .active { refresh() } }
    }
    private func pending() throws -> [DayPhotoAttachment] {
        if !model.exportingMedia { try model.photoLibraryStore.recoverExport(model.mediaScope) }
        return PhotoLibraryExportService.difference(candidates, index: try model.photoLibraryStore.read(model.mediaScope), planID: plan?.id).pending
    }
    private func refresh() {
        guard !model.exportingMedia else { return }
        let auth = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        count = auth == .authorized || auth == .limited ? try? pending().count : nil
    }
    private func run(_ selected: [DayPhotoAttachment]) async {
        guard !model.exportingMedia else { return }
        model.exportingMedia = true
        progress = OHText("保存の準備中…", "正在準備儲存…")
        defer { model.exportingMedia = false; progress = nil; refresh() }
        do {
            message = try await PhotoLibraryExportService.export(selected, plan: plan, model: model, scope: model.mediaScope) { done, total in
                progress = OHText("写真アプリに保存中（\(done)/\(total)）", "正在儲存至「照片」App（\(done)/\(total)）")
            }
        } catch { message = error.localizedDescription }
    }
}
