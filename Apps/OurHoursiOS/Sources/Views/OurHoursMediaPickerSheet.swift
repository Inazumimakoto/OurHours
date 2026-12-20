import OurHoursCore
@preconcurrency import Photos
import PhotosUI
import SwiftUI

struct MediaPickerButton<Content: View>: View {
    @Environment(AppModel.self) private var model
    var destination = MediaImportDestination()
    var onLimit: ((PlusPaywallTrigger) -> Void)?
    var staged: Binding<[String]>?
    var destinationIDs: Set<UUID>?
    @ViewBuilder let label: () -> Content
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: { label() }
            .sheet(isPresented: $showing) {
                OurHoursMediaPickerSheet(destination: destination, destinationIDs: destinationIDs,
                                         allowsEmptySelection: staged != nil, selection: staged?.wrappedValue ?? []) { selected in
                    if let staged { staged.wrappedValue = selected }
                    else { try model.enqueueMedia(selected, destination: destination, onLimit: onLimit) }
                }
            }
    }
}

private struct OurHoursMediaPickerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    let destination: MediaImportDestination
    let destinationIDs: Set<UUID>?
    let allowsEmptySelection: Bool
    @State var selection: [String]
    let confirm: ([String]) throws -> Void

    @State private var auth = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @State private var album = "all"
    @State private var albums: [PHAssetCollection] = []
    @State private var assets: PHFetchResult<PHAsset>?
    @State private var reloadGeneration = UUID()
    @State private var reloadTask: Task<Void, Never>?
    @State private var displayedAlbum = "all"
    @State private var added = Set<String>()
    @State private var saved = Set<String>()
    @State private var liveSelectionCount: Int?
    @State private var isVerifyingSelection = false
    @State private var error: String?
    @State private var host: UIViewController?

    private var displayedSelectionCount: Int {
        liveSelectionCount ?? selection.count
    }

    private var canSubmit: Bool {
        if liveSelectionCount != nil { return false }
        if selection.isEmpty { return allowsEmptySelection }
        return !isVerifyingSelection && (auth == .authorized || auth == .limited)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if auth == .authorized || auth == .limited {
                    if auth == .limited {
                        HStack {
                            Text(OHText("一部の写真へのアクセスを許可中", "目前僅允許存取部分照片"))
                            Spacer()
                            Button(OHText("写真を追加選択", "選取更多照片")) {
                                guard let host else { return }
                                PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: host) { @Sendable _ in
                                    Task { @MainActor in reload() }
                                }
                            }
                        }
                        .font(.footnote)
                        .padding(.horizontal)
                        .padding(.vertical, 6)
                        .background(.bar)
                    }
                    if let assets, displayedAlbum == album {
                        MediaPickerGrid(
                            assets: assets,
                            added: added,
                            saved: saved,
                            selection: $selection,
                            liveSelectionCount: $liveSelectionCount
                        )
                            .id(displayedAlbum)
                            .overlay {
                                if assets.count == 0 {
                                    ContentUnavailableView(OHText("写真・動画がありません", "沒有照片或影片"), systemImage: "photo.on.rectangle")
                                }
                            }
                    } else {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else if auth == .notDetermined { ProgressView() }
                else {
                    ContentUnavailableView {
                        Label(OHText("写真へのアクセスが必要です", "需要照片存取權限"), systemImage: "photo")
                    } actions: {
                        Button(OHText("設定を開く", "開啟設定")) { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
                    }
                }
                if displayedSelectionCount > 0 { selectionBar }
            }
            .background(PickerHost(controller: $host).frame(width: 0, height: 0))
            .navigationTitle(OHText("写真・動画を選択", "選取照片與影片"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(OHText("閉じる", "關閉")) { dismiss() } }
                ToolbarItem(placement: .principal) {
                    if auth == .authorized || auth == .limited {
                        Menu {
                            Picker(OHText("アルバム", "相簿"), selection: $album) {
                                Text(OHText("すべての写真", "所有照片")).tag("all")
                                Text(OHText("お気に入り", "喜好項目")).tag("favorites")
                                Text(OHText("動画", "影片")).tag("videos")
                                ForEach(albums, id: \.localIdentifier) { collection in
                                    Text(collection.localizedTitle ?? OHText("アルバム", "相簿")).tag(collection.localIdentifier)
                                }
                            }
                            .pickerStyle(.inline)
                        } label: {
                            HStack(spacing: 4) {
                                Text(albumTitle).font(.headline).lineLimit(1)
                                Image(systemName: "chevron.down").font(.caption.bold())
                            }
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmTitle, action: submit)
                        .disabled(!canSubmit)
                }
            }
            .alert(OHText("取り込みを開始できません", "無法開始匯入"), isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button(OHText("閉じる", "關閉")) {} } message: { Text(error ?? "") }
            .task {
                if auth == .notDetermined { auth = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }
                if !Task.isCancelled { reload() }
            }
            .onDisappear {
                reloadTask?.cancel()
                reloadGeneration = UUID()
            }
            .onChange(of: album) { if displayedAlbum != album { reload() } }
            .onChange(of: phase) { if phase == .active { reload() } }
            .onChange(of: model.libraryRevision) { refreshStatus() }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 12) {
            Text(OHText("\(displayedSelectionCount)件を選択中", "已選取 \(displayedSelectionCount) 項")).bold().monospacedDigit()
            Button(OHText("すべて解除", "清除選取")) {
                UISelectionFeedbackGenerator().selectionChanged()
                liveSelectionCount = nil
                selection.removeAll()
            }
            .font(.footnote)
            .disabled(liveSelectionCount != nil)
            Spacer(minLength: 0)
            Button("\(confirmTitle)（\(displayedSelectionCount)）", action: submit)
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .disabled(!canSubmit)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var confirmTitle: String { allowsEmptySelection ? OHText("決定", "確定") : OHText("追加", "新增") }

    private var albumTitle: String {
        switch album {
        case "all": OHText("すべての写真", "所有照片")
        case "favorites": OHText("お気に入り", "喜好項目")
        case "videos": OHText("動画", "影片")
        default: albums.first { $0.localIdentifier == album }?.localizedTitle ?? OHText("アルバム", "相簿")
        }
    }

    private func submit() {
        do {
            try confirm(selection)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func refreshStatus() {
        let all = model.allMediaAttachments
        let ids: Set<UUID>
        if let destinationIDs { ids = destinationIDs }
        else if let id = destination.wishID { ids = Set(model.wishItem(id: id)?.linkedPhotoIDs ?? []) }
        else if let id = destination.planID, let plan = model.planEvent(id: id) {
            let photos = model.mediaAttachments(for: plan)
            ids = Set((destination.dayKey.map { day in photos.filter { $0.visibleDayKeys.contains(day) } } ?? photos).map(\.id))
        }
        else if let day = destination.dayKey { ids = Set(model.photos(forDayKey: day).map(\.id)) }
        else { ids = Set(all.map(\.id)) }
        let mappings = (try? model.photoLibraryStore.read(model.mediaScope).assets) ?? [:]
        added = Set(ids.flatMap { mappings[$0] ?? [] })
        saved = Set(all.flatMap { mappings[$0.id] ?? [] })
        selection.removeAll { added.contains($0) }
    }

    private func reload() {
        reloadTask?.cancel()
        let generation = UUID()
        reloadGeneration = generation
        auth = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard auth == .authorized || auth == .limited else {
            assets = nil
            liveSelectionCount = nil
            isVerifyingSelection = false
            selection.removeAll()
            return
        }
        refreshStatus()
        let selectedAlbum = album
        let pendingSelection = selection
        isVerifyingSelection = !pendingSelection.isEmpty
        reloadTask = Task {
            let worker = Task.detached(priority: .userInitiated) {
                try Self.fetchLibrary(album: selectedAlbum, verifySelection: pendingSelection)
            }
            let result = await withTaskCancellationHandler {
                try? await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let result, !Task.isCancelled, generation == reloadGeneration else { return }
            albums = result.albums
            if album != result.resolvedAlbum { album = result.resolvedAlbum }
            displayedAlbum = result.resolvedAlbum
            assets = result.assets
            if let accessible = result.accessibleSelection {
                let checkedSet = Set(pendingSelection)
                selection.removeAll { checkedSet.contains($0) && !accessible.contains($0) }
            }
            isVerifyingSelection = false
        }
    }

    private nonisolated static func fetchLibrary(album: String, verifySelection: [String]) throws
        -> (albums: [PHAssetCollection], assets: PHFetchResult<PHAsset>, resolvedAlbum: String, accessibleSelection: Set<String>?) {
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        var albums: [PHAssetCollection] = []
        for index in 0..<collections.count {
            try Task.checkCancellation()
            albums.append(collections.object(at: index))
        }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.predicate = NSPredicate(format: "mediaType IN %@", [PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue])
        let fetched: PHFetchResult<PHAsset>
        let resolvedAlbum: String
        if album == "videos" {
            fetched = PHAsset.fetchAssets(with: .video, options: options)
            resolvedAlbum = "videos"
        } else if album == "all" {
            fetched = PHAsset.fetchAssets(with: options)
            resolvedAlbum = "all"
        } else if album == "favorites" {
            options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [options.predicate!, NSPredicate(format: "favorite == YES")])
            fetched = PHAsset.fetchAssets(with: options)
            resolvedAlbum = "favorites"
        } else if let collection = albums.first(where: { $0.localIdentifier == album }) {
            fetched = PHAsset.fetchAssets(in: collection, options: options)
            resolvedAlbum = album
        } else {
            fetched = PHAsset.fetchAssets(with: options)
            resolvedAlbum = "all"
        }
        let accessibleSelection: Set<String>?
        if verifySelection.isEmpty {
            accessibleSelection = nil
        } else {
            let found = PHAsset.fetchAssets(withLocalIdentifiers: verifySelection, options: nil)
            var accessible = Set<String>()
            for index in 0..<found.count {
                try Task.checkCancellation()
                accessible.insert(found.object(at: index).localIdentifier)
            }
            accessibleSelection = accessible
        }
        return (albums, fetched, resolvedAlbum, accessibleSelection)
    }
}

private struct PickerHost: UIViewControllerRepresentable {
    @Binding var controller: UIViewController?
    func makeUIViewController(context: Context) -> UIViewController {
        let host = UIViewController()
        Task { @MainActor in controller = host }
        return host
    }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}
