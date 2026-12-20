import AVKit
import MapKit
import OurHoursCore
import SwiftUI
import UIKit

struct MediaTransferProgressBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.unreadableImportCount > 0 {
            HStack {
                Text(OHText("アクセス範囲外・削除済み・変換できない項目を\(model.unreadableImportCount)件スキップしました。", "已略過 \(model.unreadableImportCount) 個無權存取、已刪除或無法轉換的項目。"))
                Button(OHText("閉じる", "關閉")) { model.dismissImportFailures() }
            }.font(.caption)
        }
        if model.deferredImportCount > 0 {
            HStack {
                Text(OHText("取り込み保留 \(model.deferredImportCount)件", "暫緩匯入 \(model.deferredImportCount) 項"))
                Button(OHText("再試行", "重試")) { model.requestContinuedUpload?(); model.resumeMediaImports() }
                Button(OHText("取り消す", "取消"), role: .destructive) { model.cancelDeferredImports() }
            }.font(.caption)
        }
        if let progress = model.activeMediaProgress {
            let percent = Int(progress.overallFraction * 100)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(systemName: symbolName(for: progress.phase))
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(FoamTheme.warmAccent)
                    Text(progress.detailText)
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text("\(percent)%")
                        .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                        .foregroundStyle(FoamTheme.ink.opacity(0.68))
                }

                ProgressView(value: progress.overallFraction, total: 1.0)
                    .tint(FoamTheme.warmAccent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.84))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white, lineWidth: 1)
                    }
            )
            .shadow(color: FoamTheme.ink.opacity(0.06), radius: 5, y: 2)
            .transition(.opacity.combined(with: .scale(scale: 0.98)))
        }
    }

    private func symbolName(for phase: MediaTransferProgress.Phase) -> String {
        switch phase {
        case .importing: "arrow.triangle.2.circlepath"
        case .uploading: "icloud.and.arrow.up"
        case .downloading: "icloud.and.arrow.down"
        }
    }
}

struct DayPlaceTagsSection: View {
    @Environment(AppModel.self) private var model
    let dayKey: String
    let onFocusMapCoordinate: ((GeoCoordinate) -> Void)?

    @State private var showPlacePicker = false
    @State private var initialLinkedPhotoIDs: Set<UUID> = []
    @State private var editingTag: DayPlaceTag?

    private func edit(_ tag: DayPlaceTag) {
        initialLinkedPhotoIDs = Set(model.mediaAttachments(linkedToPlaceTagID: tag.id, onDayKey: dayKey).map(\.id))
        editingTag = tag
    }
    @State private var paywallTrigger: PlusPaywallTrigger?

    var body: some View {
        let tags = model.placeTags(forDayKey: dayKey)
        let photos = model.photos(forDayKey: dayKey)

        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(tags) { tag in
                        let linkedCount = model.mediaAttachments(linkedToPlaceTagID: tag.id, onDayKey: dayKey).count
                        HStack(spacing: 4) {
                            Button {
                                edit(tag)
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: tag.coordinate != nil ? "mappin.circle.fill" : "tag.fill")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(tag.coordinate != nil ? FoamTheme.warmAccent : FoamTheme.ink.opacity(0.62))
                                    Text(tag.name)
                                        .font(FoamFont.bold(12.5, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.ink)
                                        .lineLimit(1)
                                    if linkedCount > 0 {
                                        HStack(spacing: 2) {
                                            Image(systemName: "photo.fill")
                                                .font(.system(size: 9.5, weight: .bold))
                                            Text("\(linkedCount)")
                                                .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                                        }
                                        .foregroundStyle(FoamTheme.ink.opacity(0.64))
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(FoamTheme.ink.opacity(0.08), in: Capsule())
                                    }
                                }
                            }
                            .buttonStyle(.plain)

                            if let coord = tag.coordinate, let onFocusMapCoordinate {
                                Button {
                                    onFocusMapCoordinate(coord)
                                } label: {
                                    Image(systemName: "map.fill")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(FoamTheme.ink.opacity(0.56))
                                        .frame(width: 24, height: 24)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(OHText("\(tag.name)を地図で見る", "在地圖上查看「\(tag.name)」"))
                            }
                        }
                        .padding(.leading, 10)
                        .padding(.trailing, tag.coordinate != nil && onFocusMapCoordinate != nil ? 6 : 10)
                        .padding(.vertical, 6)
                        .background {
                            SoapBubbleSurface(
                                cornerStyle: .capsule,
                                prominence: .standard,
                                isTogether: model.isTogetherNow,
                                seed: 2.4,
                                wobbleScale: 0.25,
                                animated: false
                            )
                        }
                        .contextMenu {
                            Button {
                                edit(tag)
                            } label: {
                                Label(OHText("編集・写真紐づけ", "編輯與連結照片"), systemImage: "pencil")
                            }
                            if let coord = tag.coordinate, let onFocusMapCoordinate {
                                Button {
                                    onFocusMapCoordinate(coord)
                                } label: {
                                    Label(OHText("地図で見る", "在地圖上查看"), systemImage: "map.fill")
                                }
                            }
                            Button(role: .destructive) {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                model.deleteDayPlaceTag(id: tag.id)
                            } label: {
                                Label(OHText("削除", "刪除"), systemImage: "trash")
                            }
                        }
                    }

                    Button {
                        showPlacePicker = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "mappin.and.ellipse")
                                .font(.system(size: 11.5, weight: .bold))
                            Text(OHText("場所を追加", "新增地點"))
                                .font(FoamFont.bold(12.5, relativeTo: .caption))
                        }
                        .foregroundStyle(FoamTheme.ink.opacity(0.74))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.54))
                                .overlay {
                                    Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1)
                                }
                        )
                    }
                    .buttonStyle(.plain)

                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
        }
        .sheet(isPresented: $showPlacePicker) {
            PlaceTagPickerSheet(
                title: OHText("場所を追加", "新增地點"),
                photosOnDay: photos,
                requiresCoordinate: false,
                allowsMediaAttachment: true
            ) { result in
                guard let tag = model.addDayPlaceTag(
                    dayKey: dayKey,
                    name: result.name,
                    address: result.address,
                    coordinate: result.coordinate
                ) else { return }

                for existingID in result.linkedExistingMediaIDs {
                    model.linkMedia(id: existingID, to: tag)
                }

                guard !result.newlyPickedMedia.isEmpty else { return }
                do {
                    try model.enqueueMedia(result.newlyPickedMedia, destination: .init(
                        dayKey: dayKey, placeTagID: tag.id, overrideCoordinate: tag.coordinate, overrideLocationName: tag.name
                    ), onLimit: { paywallTrigger = $0 })
                } catch { model.journalError = error.localizedDescription }
            }
        }
        .sheet(item: $editingTag) { tag in
            let linked = model.mediaAttachments(linkedToPlaceTagID: tag.id, onDayKey: dayKey)
            let linkedIDs = Set(linked.map(\.id))
            PlaceTagPickerSheet(
                title: OHText("場所を編集", "編輯地點"),
                photosOnDay: linked + photos.filter { !linkedIDs.contains($0.id) },
                requiresCoordinate: false,
                allowsMediaAttachment: true,
                initialCoordinate: tag.coordinate,
                initialName: tag.name,
                initialAddress: tag.address,
                initialLinkedMediaIDs: initialLinkedPhotoIDs,
                submitButtonTitle: OHText("保存", "儲存"),
                onOpenOnMap: onFocusMapCoordinate,
                onDelete: {
                    model.deleteDayPlaceTag(id: tag.id)
                }
            ) { result in
                guard let updatedTag = model.updateDayPlaceTag(
                    tag,
                    name: result.name,
                    address: result.address,
                    coordinate: result.coordinate
                ) else { return }

                model.updateLinkedMedia(from: initialLinkedPhotoIDs, to: result.linkedExistingMediaIDs, for: updatedTag)

                guard !result.newlyPickedMedia.isEmpty else { return }
                do {
                    try model.enqueueMedia(result.newlyPickedMedia, destination: .init(
                        dayKey: dayKey, placeTagID: updatedTag.id, overrideCoordinate: updatedTag.coordinate, overrideLocationName: updatedTag.name
                    ), onLimit: { paywallTrigger = $0 })
                } catch { model.journalError = error.localizedDescription }
            }
        }
        .plusPaywallCover(item: $paywallTrigger)
    }
}

struct DayPhotosSection: View {
    @Environment(AppModel.self) private var model
    let dayKey: String
    let onFocusMapCoordinate: ((GeoCoordinate) -> Void)?

    @State private var deletion: DayPhotoAttachment?
    @State private var viewerSelection: PhotoViewerSelection?
    @State private var editingLocationPhoto: DayPhotoAttachment?
    @State private var editingTagsPhoto: DayPhotoAttachment?
    @State private var paywallTrigger: PlusPaywallTrigger?

    private struct PhotoViewerSelection: Identifiable {
        let id: UUID
    }

    var body: some View {
        let photos = model.photos(forDayKey: dayKey)
        let processing = model.mediaImportProgress != nil

        VStack(alignment: .leading, spacing: 8) {
            MediaTransferProgressBanner()

            if photos.isEmpty {
                HStack(spacing: 8) {
                    MediaPickerButton(destination: .init(dayKey: dayKey), onLimit: { paywallTrigger = $0 }) {
                        HStack(spacing: 5) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 12, weight: .bold))
                            Text(OHText("写真・動画を追加", "新增照片與影片"))
                                .font(FoamFont.bold(12.5, relativeTo: .caption))
                        }
                        .foregroundStyle(FoamTheme.ink.opacity(0.76))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.54))
                                .overlay {
                                    Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1)
                                }
                        )
                    }
                    .disabled(processing)

                    Spacer(minLength: 0)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 10) {
                        ForEach(photos) { photo in
                            Button {
                                viewerSelection = PhotoViewerSelection(id: photo.id)
                            } label: {
                                ZStack {
                                    Group {
                                        if let image = model.dayMediaThumbnail(for: photo) {
                                            Image(uiImage: image)
                                                .resizable()
                                                .scaledToFill()
                                        } else {
                                            ZStack {
                                                Color.white.opacity(0.65)
                                                ProgressView()
                                                    .controlSize(.small)
                                                    .tint(FoamTheme.ink.opacity(0.65))
                                            }
                                        }
                                    }
                                    .frame(width: 86, height: 86)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.92), lineWidth: 2)
                                    }
                                    .shadow(color: FoamTheme.ink.opacity(0.10), radius: 5, y: 2)

                                    if model.isMediaUploading(id: photo.id) {
                                        VStack {
                                            HStack {
                                                Spacer()
                                                ProgressView()
                                                    .controlSize(.mini)
                                                    .tint(.white)
                                                    .padding(4)
                                                    .background(Color.black.opacity(0.56), in: Circle())
                                            }
                                            Spacer()
                                        }
                                        .padding(5)
                                    }

                                    if photo.mediaKind == .video {
                                        VStack {
                                            Spacer()
                                            HStack(spacing: 3) {
                                                Image(systemName: "play.fill")
                                                    .font(.system(size: 8.5, weight: .bold))
                                                if let sec = photo.durationSeconds {
                                                    Text(formattedVideoDuration(sec))
                                                        .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                                                }
                                            }
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2.5)
                                            .background(Color.black.opacity(0.62), in: Capsule())
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(5)
                                    }

                                    if photo.coordinate != nil {
                                        VStack {
                                            Spacer()
                                            HStack {
                                                Spacer()
                                                Image(systemName: "mappin.circle.fill")
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundStyle(FoamTheme.warmAccent, Color.white)
                                                    .shadow(color: FoamTheme.ink.opacity(0.18), radius: 2, y: 1)
                                            }
                                        }
                                        .padding(5)
                                    }
                                }
                                .frame(width: 86, height: 86)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(photo.locationName ?? (photo.mediaKind == .video ? OHText("この日の動画", "當天的影片") : OHText("この日の写真", "當天的照片")))
                            .contextMenu {
                                Button {
                                    editingTagsPhoto = photo
                                } label: {
                                    Label(OHText("タグを編集", "編輯標籤"), systemImage: "tag")
                                }
                                Button {
                                    editingLocationPhoto = photo
                                } label: {
                                    Label(photo.coordinate == nil ? OHText("場所を検索してつける", "搜尋並加入地點") : OHText("店舗・位置を調整", "調整店家或位置"), systemImage: "mappin.and.ellipse")
                                }
                                if let coord = photo.coordinate, let onFocusMapCoordinate {
                                    Button {
                                        onFocusMapCoordinate(coord)
                                    } label: {
                                        Label(OHText("地図で見る", "在地圖上查看"), systemImage: "map.fill")
                                    }
                                }
                                if model.canUnlinkDay(photo, day: dayKey) {
                                    Button(OHText("この日から外す", "從當天移除")) { model.unlinkDayPhoto(id: photo.id, day: dayKey) }
                                }
                                Button(OHText("すべての思い出から削除", "從所有回憶中刪除"), role: .destructive) { deletion = photo }
                            }
                        }

                        MediaPickerButton(destination: .init(dayKey: dayKey), onLimit: { paywallTrigger = $0 }) {
                            VStack(spacing: 4) {
                                Image(systemName: "plus")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.68))
                                Text(OHText("写真・動画", "照片與影片"))
                                    .font(FoamFont.bold(10.5, relativeTo: .caption2))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.62))
                            }
                            .frame(width: 86, height: 86)
                            .background(
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(Color.white.opacity(0.50))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.86), lineWidth: 1.5)
                                    }
                            )
                        }
                        .disabled(processing)
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 2)
                }
            }
        }
        .confirmationDialog(OHText("すべての日・予定・場所・ウィッシュからこの項目を削除しますか？", "要從所有日期、行程、地點和願望中刪除這個項目嗎？"),
                            isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }),
                            titleVisibility: .visible, presenting: deletion) { photo in
            Button(OHText("すべての思い出から削除", "從所有回憶中刪除"), role: .destructive) { model.deleteDayPhoto(id: photo.id) }
        }
        .fullScreenCover(item: $viewerSelection) { selection in
            DayPhotoViewerSheet(
                dayKey: dayKey,
                initialPhotoID: selection.id,
                onFocusMapCoordinate: onFocusMapCoordinate
            )
        }
        .sheet(item: $editingLocationPhoto) { photo in
            PlaceTagPickerSheet(
                title: photo.coordinate == nil ? OHText("場所を検索してつける", "搜尋並加入地點") : OHText("店舗・位置を調整", "調整店家或位置"),
                photosOnDay: model.photos(forDayKey: photo.dayKey),
                existingPlaceTagsOnDay: model.placeTags(forDayKey: photo.dayKey),
                requiresCoordinate: true,
                allowsMediaAttachment: false,
                initialCoordinate: photo.coordinate,
                initialName: photo.locationName,
                submitButtonTitle: OHText("保存", "儲存")
            ) { result in
                model.updateDayPhotoLocation(
                    id: photo.id,
                    coordinate: result.coordinate,
                    locationName: result.name,
                    placeTagID: result.selectedExistingPlaceTagID
                )
            }
        }
        .sheet(item: $editingTagsPhoto) { photo in
            PhotoTagEditorSheet(photoID: photo.id)
        }
        .plusPaywallCover(item: $paywallTrigger)
    }

    private func formattedVideoDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct DayPhotoViewerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let dayKey: String?
    let initialPhotoID: UUID
    var scopedPhotoIDs: [UUID]? = nil
    var albumPhotoIDs: [UUID]? = nil
    var headerTitle: String? = nil
    var onFocusMapCoordinate: ((GeoCoordinate) -> Void)? = nil
    var onOpenDayDetail: ((String) -> Void)? = nil

    @State private var failedDownload: UUID?
    @State private var retryDownload = 0
    @State private var selectedPhotoID: UUID
    @State private var showsChrome = true
    @State private var showLocationPicker = false
    @State private var showTagEditor = false
    @State private var confirmDelete = false

    init(
        dayKey: String?,
        initialPhotoID: UUID,
        scopedPhotoIDs: [UUID]? = nil,
        albumPhotoIDs: [UUID]? = nil,
        headerTitle: String? = nil,
        onFocusMapCoordinate: ((GeoCoordinate) -> Void)? = nil,
        onOpenDayDetail: ((String) -> Void)? = nil
    ) {
        self.dayKey = dayKey
        self.initialPhotoID = initialPhotoID
        self.scopedPhotoIDs = scopedPhotoIDs
        self.albumPhotoIDs = albumPhotoIDs
        self.headerTitle = headerTitle
        self.onFocusMapCoordinate = onFocusMapCoordinate
        self.onOpenDayDetail = onOpenDayDetail
        _selectedPhotoID = State(initialValue: initialPhotoID)
    }

    private var visiblePhotos: [DayPhotoAttachment] {
        if let ids = albumPhotoIDs ?? scopedPhotoIDs {
            return ids.compactMap { model.mediaAttachment(id: $0) }
        }
        guard let dayKey else { return model.allMediaAttachments }
        return model.photos(forDayKey: dayKey)
    }

    @State private var viewingLease: PairAssetStore.Lease?

    var body: some View {
        let photos = visiblePhotos
        let currentPhoto = photos.first(where: { $0.id == selectedPhotoID }) ?? photos.first

        ZStack {
            Color.black
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    toggleChrome()
                }

            if photos.isEmpty {
                Color.clear.onAppear { dismiss() }
            } else {
                TabView(selection: $selectedPhotoID) {
                    ForEach(photos) { photo in
                        Group {
                            if photo.mediaKind == .video {
                                DayVideoPlayerView(item: photo)
                            } else if let image = model.dayPhotoImage(id: photo.id) {
                                ZoomablePhotoView(image: image) {
                                    toggleChrome()
                                }
                            } else {
                                ProgressView()
                                    .tint(.white)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        toggleChrome()
                                    }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .tag(photo.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: (showsChrome && photos.count > 1) ? .automatic : .never))

                if showsChrome {
                    chromeOverlay(photos: photos, currentPhoto: currentPhoto)
                        .transition(.opacity)
                }
            }
        }
        .statusBarHidden(!showsChrome)
        .onDisappear { viewingLease = nil; model.scheduleMediaTrim() }
        .overlay(alignment: .bottom) {
            if let currentPhoto, failedDownload == currentPhoto.id {
                Button(OHText("ダウンロードを再試行", "重新下載")) { retryDownload += 1 }
                    .buttonStyle(.borderedProminent)
                    .padding(.bottom, 90)
            }
        }
        .task(id: "\(currentPhoto?.id.uuidString ?? "")-\(retryDownload)") {
            failedDownload = nil
            viewingLease = currentPhoto.map { model.pinMedia($0) }
            guard let currentPhoto else { return }
            do {
                _ = try await model.originalFile(for: currentPhoto)
            } catch {
                if !Task.isCancelled { failedDownload = currentPhoto.id }
            }
        }
        .onChange(of: currentPhoto?.id) { _, _ in
            if currentPhoto?.mediaKind == .video && !showsChrome {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showsChrome = true
                }
            }
        }
        .confirmationDialog(
            OHText("すべての日・予定・場所・ウィッシュからこの項目を削除しますか？", "要從所有日期、行程、地點和願望中刪除這個項目嗎？"),
            isPresented: $confirmDelete,
            titleVisibility: .visible
        ) {
            if let currentPhoto {
                if let dayKey, model.canUnlinkDay(currentPhoto, day: dayKey) {
                    Button(OHText("この日から外す", "從當天移除")) { model.unlinkDayPhoto(id: currentPhoto.id, day: dayKey) }
                }
                Button(OHText("すべての思い出から削除", "從所有回憶中刪除"), role: .destructive) {
                    let remaining = visiblePhotos.filter { $0.id != currentPhoto.id }
                    model.deleteDayPhoto(id: currentPhoto.id)
                    if let next = remaining.first {
                        selectedPhotoID = next.id
                    } else {
                        dismiss()
                    }
                }
            }
            Button(OHText("キャンセル", "取消"), role: .cancel) {}
        }
        .sheet(isPresented: $showLocationPicker) {
            if let currentPhoto {
                PlaceTagPickerSheet(
                    title: currentPhoto.coordinate == nil ? OHText("場所を検索してつける", "搜尋並加入地點") : OHText("店舗・位置を調整", "調整店家或位置"),
                    photosOnDay: model.photos(forDayKey: currentPhoto.dayKey),
                    existingPlaceTagsOnDay: model.placeTags(forDayKey: currentPhoto.dayKey),
                    requiresCoordinate: true,
                    allowsMediaAttachment: false,
                    initialCoordinate: currentPhoto.coordinate,
                    initialName: currentPhoto.locationName,
                    submitButtonTitle: OHText("保存", "儲存")
                ) { result in
                    model.updateDayPhotoLocation(
                        id: currentPhoto.id,
                        coordinate: result.coordinate,
                        locationName: result.name,
                        placeTagID: result.selectedExistingPlaceTagID
                    )
                }
            }
        }
        .sheet(isPresented: $showTagEditor) {
            if let currentPhoto {
                PhotoTagEditorSheet(photoID: currentPhoto.id)
            }
        }
    }

    private func toggleChrome() {
        withAnimation(.easeInOut(duration: 0.2)) {
            showsChrome.toggle()
        }
    }

    @ViewBuilder
    private func chromeOverlay(photos: [DayPhotoAttachment], currentPhoto: DayPhotoAttachment?) -> some View {
        VStack {
            HStack(spacing: 10) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.18), in: Circle())
                }

                Spacer()

                VStack(spacing: 1) {
                    if let headerTitle, !headerTitle.isEmpty {
                        Text(headerTitle)
                            .font(FoamFont.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    } else if albumPhotoIDs != nil || dayKey == nil, let currentPhoto {
                        Text(MemoryMapPinBuilder.formattedDayTitle(currentPhoto.dayKey))
                            .font(FoamFont.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(.white)
                    }
                    if let currentPhoto, let index = photos.firstIndex(where: { $0.id == currentPhoto.id }) {
                        Text("\(index + 1) / \(photos.count)")
                            .font(FoamFont.bold(headerTitle == nil && albumPhotoIDs == nil ? 14 : 12, relativeTo: .caption))
                            .foregroundStyle(.white.opacity(0.86))
                    }
                }

                Spacer()

                if let onOpenDayDetail, let currentPhoto {
                    Button {
                        dismiss()
                        onOpenDayDetail(currentPhoto.dayKey)
                    } label: {
                        Text(OHText("この日の詳細", "當天詳情"))
                            .font(FoamFont.bold(12, relativeTo: .caption))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.92), in: Capsule())
                    }
                }

                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.18), in: Circle())
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .background(
                LinearGradient(
                    colors: [Color.black.opacity(0.62), Color.black.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            Spacer()

            if let currentPhoto {
                VStack(alignment: .leading, spacing: 10) {
                    PhotoLibraryExportButton(photos: [currentPhoto]).foregroundStyle(.white)
                    if let capturedAt = currentPhoto.capturedAt {
                        Text(capturedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(FoamFont.medium(12.5, relativeTo: .caption))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    if let place = currentPhoto.locationName, !place.isEmpty {
                        Label(place, systemImage: "mappin.circle.fill")
                            .font(FoamFont.bold(14.5, relativeTo: .subheadline))
                            .foregroundStyle(.white)
                    }

                    if !currentPhoto.tags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(currentPhoto.tags, id: \.self) { tag in
                                    Button {
                                        showTagEditor = true
                                    } label: {
                                        Text("#\(tag)")
                                            .font(FoamFont.bold(12, relativeTo: .caption))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.white.opacity(0.22), in: Capsule())
                                            .overlay {
                                                Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.8)
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button {
                                showTagEditor = true
                            } label: {
                                Label(currentPhoto.tags.isEmpty ? OHText("タグをつける", "加上標籤") : OHText("タグを編集", "編輯標籤"), systemImage: "tag.fill")
                                    .font(FoamFont.bold(13, relativeTo: .caption))
                                    .foregroundStyle(currentPhoto.tags.isEmpty ? FoamTheme.ink : .white)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .background(
                                        currentPhoto.tags.isEmpty ? Color.white : Color.white.opacity(0.24),
                                        in: Capsule()
                                    )
                            }

                            if currentPhoto.coordinate == nil {
                                Button {
                                    showLocationPicker = true
                                } label: {
                                    Label(OHText("場所を検索してつける", "搜尋並加入地點"), systemImage: "magnifyingglass")
                                        .font(FoamFont.bold(13, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.ink)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(Color.white, in: Capsule())
                                }
                            } else {
                                if let coord = currentPhoto.coordinate, let onFocusMapCoordinate {
                                    Button {
                                        dismiss()
                                        onFocusMapCoordinate(coord)
                                    } label: {
                                        Label(OHText("地図で見る", "在地圖上查看"), systemImage: "map.fill")
                                            .font(FoamFont.bold(13, relativeTo: .caption))
                                            .foregroundStyle(FoamTheme.ink)
                                            .padding(.horizontal, 13)
                                            .padding(.vertical, 8)
                                            .background(Color.white, in: Capsule())
                                    }
                                }

                                Button {
                                    showLocationPicker = true
                                } label: {
                                    Label(OHText("店舗・位置を調整", "調整店家或位置"), systemImage: "mappin.and.ellipse")
                                        .font(FoamFont.bold(13, relativeTo: .caption))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 8)
                                        .background(Color.white.opacity(0.24), in: Capsule())
                                }

                                Button {
                                    model.updateDayPhotoLocation(
                                        id: currentPhoto.id,
                                        coordinate: nil,
                                        locationName: nil,
                                        placeTagID: nil
                                    )
                                } label: {
                                    Text(OHText("外す", "移除"))
                                        .font(FoamFont.bold(12.5, relativeTo: .caption))
                                        .foregroundStyle(.white.opacity(0.84))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 8)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(
                    LinearGradient(
                        colors: [Color.black.opacity(0), Color.black.opacity(0.75)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
    }
}

private struct DayVideoPlayerView: View {
    @Environment(AppModel.self) private var model
    let item: DayPhotoAttachment

    @State private var player: AVPlayer?
    @State private var playbackLease: PairAssetStore.Lease?

    var body: some View {
        let videoURL = model.dayVideoURL(id: item.id)
        ZStack {
            if let player, videoURL != nil {
                VideoPlayer(player: player)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                if let thumb = model.dayMediaThumbnail(for: item) {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFit()
                        .opacity(0.6)
                }
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(.white)
                    Text(OHText("動画を読み込み中…", "正在載入影片⋯"))
                        .font(FoamFont.medium(13, relativeTo: .caption))
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
        }
        .onChange(of: videoURL, initial: true) { _, newURL in
            if let newURL {
                if (player?.currentItem?.asset as? AVURLAsset)?.url != newURL {
                    player?.pause()
                    playbackLease = model.pinMedia(item)
                    player = AVPlayer(url: newURL)
                }
            } else {
                player?.pause()
                player = nil
            }
        }
        .onDisappear {
            player?.pause()
            player = nil
            playbackLease = nil
        }
    }
}

private struct ZoomablePhotoView: UIViewRepresentable {
    let image: UIImage
    let onSingleTap: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = ZoomContainerScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1.0
        scrollView.maximumZoomScale = 4.0
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.backgroundColor = .clear

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        scrollView.addSubview(imageView)
        scrollView.imageView = imageView
        context.coordinator.scrollView = scrollView
        context.coordinator.imageView = imageView
        context.coordinator.lastImage = image
        context.coordinator.onSingleTap = onSingleTap

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap))
        singleTap.numberOfTapsRequired = 1
        singleTap.require(toFail: doubleTap)
        scrollView.addGestureRecognizer(singleTap)

        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.onSingleTap = onSingleTap
        if context.coordinator.lastImage !== image {
            context.coordinator.lastImage = image
            context.coordinator.imageView?.image = image
            scrollView.setZoomScale(1.0, animated: false)
            scrollView.setNeedsLayout()
        }
    }

    final class ZoomContainerScrollView: UIScrollView {
        weak var imageView: UIImageView?

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let imageView else { return }
            if zoomScale <= 1.001 {
                imageView.frame = bounds
                contentSize = bounds.size
            } else {
                let offsetX = max((bounds.width - contentSize.width) * 0.5, 0)
                let offsetY = max((bounds.height - contentSize.height) * 0.5, 0)
                imageView.center = CGPoint(
                    x: contentSize.width * 0.5 + offsetX,
                    y: contentSize.height * 0.5 + offsetY
                )
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var scrollView: UIScrollView?
        weak var imageView: UIImageView?
        var lastImage: UIImage?
        var onSingleTap: (() -> Void)?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            scrollView.setNeedsLayout()
        }

        @objc func handleSingleTap() {
            onSingleTap?()
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let scrollView, let imageView else { return }
            if scrollView.zoomScale > 1.05 {
                scrollView.setZoomScale(1.0, animated: true)
            } else {
                let point = recognizer.location(in: imageView)
                let zoomScale: CGFloat = 2.5
                let width = scrollView.bounds.width / zoomScale
                let height = scrollView.bounds.height / zoomScale
                let rect = CGRect(
                    x: point.x - width * 0.5,
                    y: point.y - height * 0.5,
                    width: width,
                    height: height
                )
                scrollView.zoom(to: rect, animated: true)
            }
        }
    }
}

struct PlaceTagSelectionResult {
    let name: String
    let address: String?
    let coordinate: GeoCoordinate?
    let selectedExistingPlaceTagID: UUID?
    let linkedExistingMediaIDs: Set<UUID>
    let newlyPickedMedia: [String]
}

private struct ResolvedPlaceCandidate: Identifiable, Sendable {
    let id = UUID()
    let name: String
    let address: String?
    let coordinate: GeoCoordinate
}

struct PlaceTagPickerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let title: String
    let photosOnDay: [DayPhotoAttachment]
    var existingPlaceTagsOnDay: [DayPlaceTag] = []
    var requiresCoordinate = false
    var allowsMediaAttachment = true
    var initialCoordinate: GeoCoordinate? = nil
    var initialName: String? = nil
    var initialAddress: String? = nil
    var initialLinkedMediaIDs: Set<UUID> = []
    var submitButtonTitle: String? = nil
    var onOpenOnMap: ((GeoCoordinate) -> Void)? = nil
    var onDelete: (() -> Void)? = nil
    let onSelect: (PlaceTagSelectionResult) -> Void

    @State private var searchHelper = PlaceSearchHelper()
    @State private var locationFetcher = OneShotLocationFetcher()
    @State private var placeName: String
    @State private var selectedAddress: String?
    @State private var selectedCoordinate: GeoCoordinate?
    @State private var selectedExistingPlaceTagID: UUID?
    @State private var cameraPosition: MapCameraPosition
    @State private var currentMapRegion: MKCoordinateRegion?
    @State private var selectedMapFeature: MapFeature?
    @State private var directSearchResults: [ResolvedPlaceCandidate] = []
    @State private var didManuallyEditName = false
    @State private var didLockChosenStoreName = false
    @State private var didInteractWithMap = false
    @State private var isResolving = false
    @State private var linkedExistingMediaIDs: Set<UUID>
    @State private var stagedPickerItems: [String] = []
    @State private var lastFeatureSelectTime = Date.distantPast
    @State private var pendingRawTapTask: Task<Void, Never>?
    @State private var confirmDelete = false
    @FocusState private var isSearchFocused: Bool

    init(
        title: String,
        photosOnDay: [DayPhotoAttachment],
        existingPlaceTagsOnDay: [DayPlaceTag] = [],
        requiresCoordinate: Bool = false,
        allowsMediaAttachment: Bool = true,
        initialCoordinate: GeoCoordinate? = nil,
        initialName: String? = nil,
        initialAddress: String? = nil,
        initialLinkedMediaIDs: Set<UUID> = [],
        submitButtonTitle: String? = nil,
        onOpenOnMap: ((GeoCoordinate) -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        onSelect: @escaping (PlaceTagSelectionResult) -> Void
    ) {
        self.title = title
        self.photosOnDay = photosOnDay
        self.existingPlaceTagsOnDay = existingPlaceTagsOnDay
        self.requiresCoordinate = requiresCoordinate
        self.allowsMediaAttachment = allowsMediaAttachment
        self.initialCoordinate = initialCoordinate
        self.initialName = initialName
        self.initialAddress = initialAddress
        self.initialLinkedMediaIDs = initialLinkedMediaIDs
        self.submitButtonTitle = submitButtonTitle
        self.onOpenOnMap = onOpenOnMap
        self.onDelete = onDelete
        self.onSelect = onSelect

        let trimmedInitName = initialName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        _selectedCoordinate = State(initialValue: initialCoordinate)
        _placeName = State(initialValue: initialName ?? "")
        _selectedAddress = State(initialValue: initialAddress)
        _linkedExistingMediaIDs = State(initialValue: initialLinkedMediaIDs)
        _didLockChosenStoreName = State(initialValue: !trimmedInitName.isEmpty)

        if let coord = initialCoordinate, coord.isValid {
            _cameraPosition = State(initialValue: .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: coord.latitude, longitude: coord.longitude),
                span: MKCoordinateSpan(latitudeDelta: 0.015, longitudeDelta: 0.015)
            )))
        } else if let photoCoord = photosOnDay.compactMap(\.coordinate).first(where: \.isValid) {
            _cameraPosition = State(initialValue: .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: photoCoord.latitude, longitude: photoCoord.longitude),
                span: MKCoordinateSpan(latitudeDelta: 0.03, longitudeDelta: 0.03)
            )))
        } else {
            _cameraPosition = State(initialValue: .region(MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 35.6812, longitude: 139.7671),
                span: MKCoordinateSpan(latitudeDelta: 0.12, longitudeDelta: 0.12)
            )))
        }
    }

    private var trimmedPlaceName: String {
        placeName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSubmit: Bool {
        let hasName = !trimmedPlaceName.isEmpty || !searchHelper.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if requiresCoordinate {
            return hasName && selectedCoordinate?.isValid == true
        }
        return hasName
    }

    var body: some View {
        NavigationStack {
            List {
                Section(OHText("スポット検索・表示名", "搜尋地點與設定顯示名稱")) {
                    HStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.secondary)
                            TextField(OHText("店名・駅・スポット名を検索", "搜尋店名、車站或景點"), text: $searchHelper.query)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.search)
                                .focused($isSearchFocused)
                                .onChange(of: searchHelper.query) { _, _ in
                                    if !directSearchResults.isEmpty {
                                        directSearchResults = []
                                    }
                                }
                                .onSubmit {
                                    performExplicitSearch()
                                }
                            if !searchHelper.query.isEmpty {
                                Button {
                                    searchHelper.query = ""
                                    directSearchResults = []
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(OHText("検索文字をクリア", "清除搜尋文字"))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            Color(.secondarySystemBackground),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )

                        Button {
                            performExplicitSearch()
                        } label: {
                            Text(OHText("検索", "搜尋"))
                                .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(FoamTheme.ink, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(searchHelper.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isResolving)
                    }

                    if !directSearchResults.isEmpty {
                        ForEach(directSearchResults) { candidate in
                            Button {
                                applyResolvedStore(
                                    name: candidate.name,
                                    address: candidate.address,
                                    coordinate: candidate.coordinate,
                                    spanDelta: 0.008
                                )
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(candidate.name)
                                        .font(FoamFont.bold(14.5, relativeTo: .subheadline))
                                        .foregroundStyle(FoamTheme.ink)
                                    if let address = candidate.address, !address.isEmpty {
                                        Text(address)
                                            .font(FoamFont.regular(12, relativeTo: .caption))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    } else if !searchHelper.suggestions.isEmpty {
                        ForEach(searchHelper.suggestions.prefix(5)) { suggestion in
                            Button {
                                resolveAndSelect(suggestion)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(suggestion.title)
                                        .font(FoamFont.bold(14.5, relativeTo: .subheadline))
                                        .foregroundStyle(FoamTheme.ink)
                                    if !suggestion.subtitle.isEmpty {
                                        Text(suggestion.subtitle)
                                            .font(FoamFont.regular(12, relativeTo: .caption))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .disabled(isResolving)
                        }
                    }

                    HStack(spacing: 6) {
                        TextField(OHText("表示する店名・場所名", "要顯示的店名或地點名稱"), text: Binding(
                            get: { placeName },
                            set: { newValue in
                                placeName = newValue
                                let nonEmpty = !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                didManuallyEditName = nonEmpty
                                if !nonEmpty {
                                    didLockChosenStoreName = false
                                }
                            }
                        ))
                        if !placeName.isEmpty {
                            Button {
                                placeName = ""
                                didManuallyEditName = false
                                didLockChosenStoreName = false
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(OHText("表示名をクリア", "清除顯示名稱"))
                        }
                    }
                }

                if !allowsMediaAttachment && !existingPlaceTagsOnDay.isEmpty {
                    Section(OHText("この日に登録した場所から選ぶ", "從當天已新增的地點中選擇")) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(existingPlaceTagsOnDay) { tag in
                                    Button {
                                        selectedExistingPlaceTagID = tag.id
                                        placeName = tag.name
                                        selectedAddress = tag.address
                                        didLockChosenStoreName = true
                                        didManuallyEditName = false
                                        didInteractWithMap = true
                                        if let coord = tag.coordinate, coord.isValid {
                                            selectedCoordinate = coord
                                            moveCamera(to: coord, spanDelta: 0.01)
                                        }
                                    } label: {
                                        Label(tag.name, systemImage: tag.coordinate != nil ? "mappin.circle.fill" : "tag.fill")
                                            .font(FoamFont.bold(12.5, relativeTo: .caption))
                                            .foregroundStyle(selectedExistingPlaceTagID == tag.id ? .white : FoamTheme.ink)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(
                                                selectedExistingPlaceTagID == tag.id
                                                    ? FoamTheme.ink
                                                    : Color.secondary.opacity(0.12),
                                                in: Capsule()
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        ZStack(alignment: .bottomTrailing) {
                            MapReader { proxy in
                                Map(position: $cameraPosition, selection: $selectedMapFeature) {
                                    UserAnnotation()

                                    if let coord = selectedCoordinate, coord.isValid {
                                        Marker(
                                            trimmedPlaceName.isEmpty ? OHText("選択した場所", "選取的地點") : trimmedPlaceName,
                                            coordinate: CLLocationCoordinate2D(latitude: coord.latitude, longitude: coord.longitude)
                                        )
                                        .tint(FoamTheme.warmAccent)
                                    }
                                }
                                .frame(height: 240)
                                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                .onMapCameraChange(frequency: .onEnd) { context in
                                    currentMapRegion = context.region
                                    searchHelper.updateRegion(context.region)
                                }
                                .onChange(of: selectedMapFeature) { _, feature in
                                    guard let feature else { return }
                                    lastFeatureSelectTime = .now
                                    pendingRawTapTask?.cancel()
                                    pendingRawTapTask = nil
                                    didInteractWithMap = true
                                    selectedExistingPlaceTagID = nil
                                    let coord = GeoCoordinate(
                                        latitude: feature.coordinate.latitude,
                                        longitude: feature.coordinate.longitude
                                    )
                                    let featureTitle = feature.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                                    if coord.isValid {
                                        selectedCoordinate = coord
                                        moveCamera(to: coord, spanDelta: 0.008)
                                    }
                                    if !featureTitle.isEmpty {
                                        placeName = featureTitle
                                        didLockChosenStoreName = true
                                        didManuallyEditName = false
                                    }
                                    resolveMapFeature(feature)
                                }
                                .simultaneousGesture(
                                    SpatialTapGesture().onEnded { value in
                                        let tapPoint = value.location
                                        pendingRawTapTask?.cancel()
                                        pendingRawTapTask = Task {
                                            try? await Task.sleep(for: .milliseconds(120))
                                            guard !Task.isCancelled else { return }
                                            guard Date.now.timeIntervalSince(lastFeatureSelectTime) > 0.25 else { return }
                                            if let clCoord = proxy.convert(tapPoint, from: .local) {
                                                let geo = GeoCoordinate(latitude: clCoord.latitude, longitude: clCoord.longitude)
                                                if geo.isValid {
                                                    dropPin(at: geo)
                                                }
                                            }
                                        }
                                    }
                                )
                            }

                            Button {
                                recenterToCurrentLocation()
                            } label: {
                                Image(systemName: "location.fill")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(FoamTheme.ink)
                                    .frame(width: 36, height: 36)
                                    .background(.ultraThinMaterial, in: Circle())
                                    .overlay {
                                        Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1)
                                    }
                                    .shadow(color: Color.black.opacity(0.16), radius: 4, y: 2)
                            }
                            .buttonStyle(.plain)
                            .padding(10)
                            .accessibilityLabel(OHText("現在地を表示", "顯示目前位置"))
                        }

                        HStack {
                            Text(OHText("店名アイコンまたは地図をタップして位置を合わせられます", "點一下店家圖示或地圖即可調整位置"))
                                .font(FoamFont.regular(11.5, relativeTo: .caption))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if selectedCoordinate != nil && !requiresCoordinate {
                                Button(OHText("ピンを外す", "移除圖釘")) {
                                    selectedCoordinate = nil
                                    selectedAddress = nil
                                    selectedMapFeature = nil
                                }
                                .font(FoamFont.bold(12, relativeTo: .caption))
                                .foregroundStyle(.red)
                            }
                        }

                        let geoPhotos = photosOnDay.filter { $0.coordinate?.isValid == true }
                        if !geoPhotos.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(geoPhotos) { photo in
                                        if let coord = photo.coordinate {
                                            Button {
                                                didInteractWithMap = true
                                                selectedExistingPlaceTagID = nil
                                                moveCamera(to: coord, spanDelta: 0.012)
                                                selectedCoordinate = coord
                                                if let locName = photo.locationName,
                                                   !didManuallyEditName,
                                                   !didLockChosenStoreName || trimmedPlaceName.isEmpty {
                                                    placeName = locName
                                                    didLockChosenStoreName = true
                                                }
                                            } label: {
                                                Label(
                                                    photo.locationName ?? OHText("写真の位置を使う", "使用照片的拍攝位置"),
                                                    systemImage: "photo.circle.fill"
                                                )
                                                .font(FoamFont.bold(12, relativeTo: .caption))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(Color.secondary.opacity(0.12), in: Capsule())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                } header: {
                    Text(OHText("地図でピンを合わせる\(requiresCoordinate ? "" : "（任意）")", "在地圖上調整圖釘位置\(requiresCoordinate ? "" : "（選填）")"))
                }

                if allowsMediaAttachment {
                    Section(OHText("この場所に写真・動画を紐づける（任意）", "將照片和影片連結到這個地點（選填）")) {
                        if !photosOnDay.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(photosOnDay) { item in
                                        let isLinked = linkedExistingMediaIDs.contains(item.id)
                                        Button {
                                            if isLinked {
                                                linkedExistingMediaIDs.remove(item.id)
                                            } else {
                                                linkedExistingMediaIDs.insert(item.id)
                                            }
                                        } label: {
                                            ZStack(alignment: .topTrailing) {
                                                Group {
                                                    if let image = model.dayMediaThumbnail(for: item) {
                                                        Image(uiImage: image)
                                                            .resizable()
                                                            .scaledToFill()
                                                    } else {
                                                        Color.secondary.opacity(0.15)
                                                    }
                                                }
                                                .frame(width: 64, height: 64)
                                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                                .overlay {
                                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                        .strokeBorder(isLinked ? FoamTheme.warmAccent : Color.clear, lineWidth: 2.5)
                                                }

                                                Image(systemName: isLinked ? "checkmark.circle.fill" : "circle")
                                                    .font(.system(size: 16, weight: .bold))
                                                    .foregroundStyle(isLinked ? FoamTheme.warmAccent : .white, Color.white)
                                                    .shadow(radius: 2)
                                                    .padding(4)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }

                        let stagedCount = stagedPickerItems.count
                        MediaPickerButton(staged: $stagedPickerItems, destinationIDs: linkedExistingMediaIDs) {
                            HStack {
                                Label(OHText("新しく写真・動画を選んで追加", "選取並新增其他照片與影片"), systemImage: "photo.on.rectangle.angled")
                                Spacer()
                                if stagedCount > 0 {
                                    Text(OHText("\(stagedCount)件", "\(stagedCount) 項"))
                                        .font(FoamFont.bold(13, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.warmAccent)
                                }
                            }
                        }
                    }
                }

                if (selectedCoordinate?.isValid == true && onOpenOnMap != nil) || onDelete != nil {
                    Section {
                        if let coord = selectedCoordinate, coord.isValid, let onOpenOnMap {
                            Button {
                                dismiss()
                                onOpenOnMap(coord)
                            } label: {
                                Label(OHText("地図で見る", "在地圖上查看"), systemImage: "map.fill")
                            }
                        }
                        if onDelete != nil {
                            Button(role: .destructive) {
                                confirmDelete = true
                            } label: {
                                Label(OHText("この場所を削除", "刪除這個地點"), systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .font(FoamFont.medium(15))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(OHText("閉じる", "關閉")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(submitButtonTitle ?? (requiresCoordinate ? "設定" : OHText("追加", "新增"))) {
                        submit()
                    }
                    .font(FoamFont.bold(15, relativeTo: .body))
                    .disabled(!canSubmit || isResolving)
                }
            }
            .confirmationDialog(OHText("この場所タグを削除しますか？", "要刪除這個地點標籤嗎？"), isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(OHText("削除する", "刪除"), role: .destructive) {
                    onDelete?()
                    dismiss()
                }
                Button(OHText("キャンセル", "取消"), role: .cancel) {}
            }
            .task {
                if initialCoordinate == nil {
                    if let currentCoord = await locationFetcher.fetchCurrentCoordinate(requestAuthorizationIfNeeded: true),
                       !didInteractWithMap,
                       selectedCoordinate == nil,
                       directSearchResults.isEmpty {
                        moveCamera(to: currentCoord, spanDelta: 0.025)
                    }
                }
            }
            .onDisappear {
                pendingRawTapTask?.cancel()
            }
        }
        .preferredColorScheme(.light)
    }

    private func submit() {
        let finalName = trimmedPlaceName.isEmpty
            ? searchHelper.query.trimmingCharacters(in: .whitespacesAndNewlines)
            : trimmedPlaceName
        guard !finalName.isEmpty else { return }
        onSelect(PlaceTagSelectionResult(
            name: finalName,
            address: selectedAddress,
            coordinate: selectedCoordinate,
            selectedExistingPlaceTagID: selectedExistingPlaceTagID,
            linkedExistingMediaIDs: linkedExistingMediaIDs,
            newlyPickedMedia: stagedPickerItems
        ))
        dismiss()
    }

    private func recenterToCurrentLocation() {
        didInteractWithMap = true
        Task {
            if let coord = await locationFetcher.fetchCurrentCoordinate(requestAuthorizationIfNeeded: true) {
                moveCamera(to: coord, spanDelta: 0.018)
            }
        }
    }

    private func applyResolvedStore(
        name: String,
        address: String?,
        coordinate: GeoCoordinate?,
        spanDelta: Double
    ) {
        isSearchFocused = false
        didInteractWithMap = true
        selectedExistingPlaceTagID = nil
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanName.isEmpty {
            placeName = cleanName
            didLockChosenStoreName = true
            didManuallyEditName = false
        }
        selectedAddress = address
        searchHelper.query = ""
        directSearchResults = []
        if let coordinate, coordinate.isValid {
            selectedCoordinate = coordinate
            moveCamera(to: coordinate, spanDelta: spanDelta)
        }
    }

    private func dropPin(at coordinate: GeoCoordinate) {
        didInteractWithMap = true
        selectedExistingPlaceTagID = nil
        selectedCoordinate = coordinate
        moveCamera(to: coordinate, spanDelta: 0.015)
        Task {
            if let details = await PhotoMetadataProcessor.reverseGeocodeDetails(for: coordinate) {
                selectedAddress = details.address
                if trimmedPlaceName.isEmpty || (!didManuallyEditName && !didLockChosenStoreName) {
                    placeName = details.name
                }
            }
        }
    }

    private func moveCamera(to coordinate: GeoCoordinate, spanDelta: Double) {
        cameraPosition = .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude),
            span: MKCoordinateSpan(latitudeDelta: spanDelta, longitudeDelta: spanDelta)
        ))
    }

    private func performExplicitSearch() {
        let query = searchHelper.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        isSearchFocused = false
        didInteractWithMap = true
        Task {
            isResolving = true
            defer { isResolving = false }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query
            request.resultTypes = [.pointOfInterest, .address]
            if let currentMapRegion {
                request.region = currentMapRegion
            }
            if let response = try? await MKLocalSearch(request: request).start() {
                let candidates: [ResolvedPlaceCandidate] = response.mapItems.prefix(6).compactMap { item in
                    let coord = GeoCoordinate(
                        latitude: item.location.coordinate.latitude,
                        longitude: item.location.coordinate.longitude
                    )
                    guard coord.isValid else { return nil }
                    let name = item.name?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let displayName = (name?.isEmpty == false ? name! : query)
                    let address = item.addressRepresentations?.cityWithContext
                        ?? item.addressRepresentations?.fullAddress(includingRegion: false, singleLine: true)
                    return ResolvedPlaceCandidate(name: displayName, address: address, coordinate: coord)
                }
                directSearchResults = candidates
                if let first = candidates.first {
                    moveCamera(to: first.coordinate, spanDelta: 0.012)
                }
            }
        }
    }

    private func resolveAndSelect(_ suggestion: PlaceSuggestion) {
        isSearchFocused = false
        didInteractWithMap = true
        Task {
            isResolving = true
            defer { isResolving = false }
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = suggestion.searchQuery
            request.resultTypes = [.pointOfInterest, .address]
            if let currentMapRegion {
                request.region = currentMapRegion
            }
            if let response = try? await MKLocalSearch(request: request).start(),
               let item = response.mapItems.first {
                let coord = GeoCoordinate(
                    latitude: item.location.coordinate.latitude,
                    longitude: item.location.coordinate.longitude
                )
                let itemName = item.name?.trimmingCharacters(in: .whitespacesAndNewlines)
                let chosenName = (item.pointOfInterestCategory != nil && itemName?.isEmpty == false)
                    ? itemName!
                    : suggestion.title
                let address = item.addressRepresentations?.cityWithContext
                    ?? item.addressRepresentations?.fullAddress(includingRegion: false, singleLine: true)
                    ?? (suggestion.subtitle.isEmpty ? nil : suggestion.subtitle)
                applyResolvedStore(
                    name: chosenName,
                    address: address,
                    coordinate: coord.isValid ? coord : selectedCoordinate,
                    spanDelta: 0.008
                )
            } else {
                applyResolvedStore(
                    name: suggestion.title,
                    address: suggestion.subtitle.isEmpty ? nil : suggestion.subtitle,
                    coordinate: selectedCoordinate,
                    spanDelta: 0.015
                )
            }
        }
    }

    private func resolveMapFeature(_ feature: MapFeature) {
        let request = MKMapItemRequest(feature: feature)
        request.getMapItem { item, _ in
            guard let item else { return }
            let itemCoord = GeoCoordinate(
                latitude: item.location.coordinate.latitude,
                longitude: item.location.coordinate.longitude
            )
            if itemCoord.isValid {
                selectedCoordinate = itemCoord
            }
            let address = item.addressRepresentations?.cityWithContext
                ?? item.addressRepresentations?.fullAddress(includingRegion: false, singleLine: true)
            if let address, !address.isEmpty {
                selectedAddress = address
            }
            if let itemName = item.name?.trimmingCharacters(in: .whitespacesAndNewlines), !itemName.isEmpty {
                placeName = itemName
                didLockChosenStoreName = true
                didManuallyEditName = false
            }
        }
    }
}

private struct PlaceSuggestion: Identifiable, Sendable {
    let id: String
    let title: String
    let subtitle: String
    let searchQuery: String
}

@MainActor
@Observable
private final class PlaceSearchHelper: NSObject, MKLocalSearchCompleterDelegate {
    var query = "" {
        didSet {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                suggestions = []
            } else {
                completer.queryFragment = trimmed
            }
        }
    }
    var suggestions: [PlaceSuggestion] = []

    @ObservationIgnored private let completer = MKLocalSearchCompleter()

    override init() {
        super.init()
        completer.resultTypes = [.pointOfInterest, .address]
        completer.delegate = self
    }

    func updateRegion(_ region: MKCoordinateRegion) {
        completer.region = region
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let mapped = completer.results.prefix(8).enumerated().map { index, item in
            let combined = item.subtitle.isEmpty ? item.title : "\(item.title) \(item.subtitle)"
            return PlaceSuggestion(
                id: "\(index)-\(item.title)-\(item.subtitle)",
                title: item.title,
                subtitle: item.subtitle,
                searchQuery: combined
            )
        }
        Task { @MainActor [weak self] in
            self?.suggestions = mapped
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        Task { @MainActor [weak self] in
            self?.suggestions = []
        }
    }
}

struct PhotoTagEditorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let photoID: UUID

    @State private var selectedTags: [String] = []
    @State private var draftTag: String = ""
    @State private var hasLoadedInitial = false
    @FocusState private var isInputFocused: Bool

    private var photo: DayPhotoAttachment? {
        model.mediaAttachment(id: photoID)
    }

    private var suggestedTags: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for candidate in model.allPhotoTags.map(\.tag) + AppModel.presetPhotoTags {
            let key = candidate.folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
            if seen.insert(key).inserted {
                result.append(candidate)
            }
        }
        return result
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let photo {
                        HStack(spacing: 12) {
                            Group {
                                if let image = model.dayMediaThumbnail(for: photo) {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    Color.white.opacity(0.75)
                                        .overlay {
                                            Image(systemName: photo.mediaKind == .video ? "video.fill" : "photo")
                                                .foregroundStyle(FoamTheme.ink.opacity(0.45))
                                        }
                                }
                            }
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.white, lineWidth: 1.5)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text(MemoryMapPinBuilder.formattedDayTitle(photo.dayKey))
                                    .font(FoamFont.bold(15, relativeTo: .headline))
                                    .foregroundStyle(FoamTheme.ink)
                                if let place = photo.locationName, !place.isEmpty {
                                    Label(place, systemImage: "mappin.circle.fill")
                                        .font(FoamFont.medium(12.5, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.ink.opacity(0.70))
                                        .lineLimit(1)
                                } else {
                                    Text(selectedTags.isEmpty ? OHText("任意のタグを追加できます", "可以自由新增標籤") : OHText("選択中のタグ \(selectedTags.count)件", "已選取 \(selectedTags.count) 個標籤"))
                                        .font(FoamFont.medium(12.5, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.ink.opacity(0.62))
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(Color.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Color.white, lineWidth: 1)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(OHText("新しいタグを追加", "新增標籤"))
                            .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink.opacity(0.76))

                        HStack(spacing: 8) {
                            TextField(OHText("タグを追加（例: ご飯、自炊）", "新增標籤（例如：美食、下廚）"), text: $draftTag)
                                .font(FoamFont.medium(15, relativeTo: .body))
                                .foregroundStyle(FoamTheme.ink)
                                .submitLabel(.done)
                                .focused($isInputFocused)
                                .onSubmit {
                                    addDraftTags()
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(Color.white, lineWidth: 1)
                                }

                            Button {
                                addDraftTags()
                            } label: {
                                Text(OHText("追加", "新增"))
                                    .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(
                                        draftTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                            ? FoamTheme.ink.opacity(0.28)
                                            : FoamTheme.ink,
                                        in: Capsule()
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(draftTag.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }

                    if !selectedTags.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(OHText("ついているタグ", "已加上的標籤"))
                                .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                                .foregroundStyle(FoamTheme.ink.opacity(0.76))

                            TagFlowLayout(spacing: 8) {
                                ForEach(selectedTags, id: \.self) { tag in
                                    Button {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        selectedTags.removeAll { matchesTag($0, tag) }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Text("#\(tag)")
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.system(size: 12))
                                                .foregroundStyle(.white.opacity(0.84))
                                        }
                                        .font(FoamFont.bold(13, relativeTo: .caption))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(FoamTheme.warmAccent, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(OHText("候補からえらぶ", "從建議中選擇"))
                            .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink.opacity(0.76))

                        TagFlowLayout(spacing: 8) {
                            ForEach(suggestedTags, id: \.self) { tag in
                                let isSelected = selectedTags.contains { matchesTag($0, tag) }
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    toggleTag(tag)
                                } label: {
                                    HStack(spacing: 5) {
                                        Text("#\(tag)")
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10.5, weight: .bold))
                                        }
                                    }
                                    .font(FoamFont.bold(13, relativeTo: .caption))
                                    .foregroundStyle(isSelected ? .white : FoamTheme.ink.opacity(0.84))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(
                                        Capsule()
                                            .fill(isSelected ? FoamTheme.ink : Color.white.opacity(0.88))
                                            .overlay {
                                                if !isSelected {
                                                    Capsule().strokeBorder(Color.white, lineWidth: 1)
                                                }
                                            }
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(18)
            }
            .background {
                FoamTheme.sky(together: model.isTogetherNow)
                    .ignoresSafeArea()
            }
            .navigationTitle(OHText("写真のタグ", "照片標籤"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(OHText("キャンセル", "取消")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(OHText("保存", "儲存")) {
                        addDraftTags()
                        model.updateDayPhotoTags(id: photoID, tags: selectedTags)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .onAppear {
                guard !hasLoadedInitial else { return }
                hasLoadedInitial = true
                selectedTags = photo?.tags ?? []
            }
        }
        .preferredColorScheme(.light)
        .presentationDetents([.medium, .large])
    }

    private func addDraftTags() {
        let parts = draftTag
            .replacingOccurrences(of: "、", with: ",")
            .split(separator: ",")
            .map(String.init)
        let incoming = DayPhotoAttachment.normalizedTags(parts)
        guard !incoming.isEmpty else {
            draftTag = ""
            return
        }
        selectedTags = DayPhotoAttachment.normalizedTags(selectedTags + incoming)
        draftTag = ""
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func toggleTag(_ tag: String) {
        if selectedTags.contains(where: { matchesTag($0, tag) }) {
            selectedTags.removeAll { matchesTag($0, tag) }
        } else {
            selectedTags = DayPhotoAttachment.normalizedTags(selectedTags + [tag])
        }
    }

    private func matchesTag(_ lhs: String, _ rhs: String) -> Bool {
        lhs.folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
            == rhs.folding(options: [.caseInsensitive, .widthInsensitive], locale: .current)
    }
}

private struct TagFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
