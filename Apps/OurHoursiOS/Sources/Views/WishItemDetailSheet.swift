import OurHoursCore
import SwiftUI

struct WishDetailRoute: Identifiable, Equatable {
    let id: UUID
}

struct WishItemDetailSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let wishID: UUID
    var onOpenDayDate: ((Date) -> Void)? = nil
    var onFocusMapCoordinate: ((GeoCoordinate) -> Void)? = nil

    @State private var didLoad = false
    @State private var baselineWish: PairWishItem?
    @State private var title = ""
    @State private var category: PairWishCategory = .outing
    @State private var isCompleted = false
    @State private var completedDate = Date.now
    @State private var linkedPhotoIDs: [UUID] = []
    @State private var note = ""
    @State private var showAlbumPicker = false
    @State private var suggestedDayKey: String? = nil
    @State private var viewerPhotoID: UUID? = nil
    @State private var confirmDelete = false
    @State private var paywallTrigger: PlusPaywallTrigger?

    private var completedDayKey: String {
        EncounterCalendarAggregator.dayKey(for: completedDate)
    }

    private var currentWish: PairWishItem? {
        model.wishItem(id: wishID)
    }

    private var linkedAttachments: [DayPhotoAttachment] {
        linkedPhotoIDs.compactMap { model.mediaAttachment(id: $0) }
    }

    private var firstValidCoordinate: GeoCoordinate? {
        for item in linkedAttachments {
            if let coord = item.coordinate, coord.isValid {
                return coord
            }
            if let tagID = item.placeTagID,
               let tag = model.placeTags(forDayKey: item.dayKey).first(where: { $0.id == tagID }),
               let coord = tag.coordinate, coord.isValid {
                return coord
            }
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                FoamTheme.sky(together: model.isTogetherNow).ignoresSafeArea()
                FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true).ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        basicCard
                        completionAndDateCard
                        linkedPhotosCard
                        noteCard
                        if isCompleted {
                            reflectionActionsCard
                        }

                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label(OHText("この項目を削除", "刪除此項目"), systemImage: "trash")
                                .font(FoamFont.bold(14, relativeTo: .subheadline))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(OHText("やりたいこと詳細", "願望詳情"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(OHText("完了", "完成")) {
                        commitChanges()
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
        }
        .preferredColorScheme(.light)
        .font(FoamFont.medium(16))
        .foregroundStyle(FoamTheme.ink)
        .onAppear {
            loadInitialState()
        }
        .onChange(of: currentWish) { old, updated in
            let prior = Set(old?.linkedPhotoIDs ?? [])
            if let day = updated?.linkedPhotoIDs.filter({ !prior.contains($0) })
                .compactMap({ model.mediaAttachment(id: $0)?.dayKey }).first(where: { $0 != completedDayKey }) {
                suggestedDayKey = day
            }
            reconcileRemoteUpdate(updated)
        }
        .onDisappear {
            commitChanges()
        }
        .sheet(isPresented: $showAlbumPicker) {
            WishAlbumPhotoPickerSheet(
                selectedPhotoIDs: $linkedPhotoIDs,
                onNewlySelected: { attachment in
                    if attachment.dayKey != completedDayKey {
                        suggestedDayKey = attachment.dayKey
                    }
                    commitChanges()
                }
            )
        }
        .fullScreenCover(item: Binding(
            get: { viewerPhotoID.map { ViewerIDBox(id: $0) } },
            set: { viewerPhotoID = $0?.id }
        )) { box in
            DayPhotoViewerSheet(
                dayKey: nil,
                initialPhotoID: box.id,
                albumPhotoIDs: linkedPhotoIDs,
                headerTitle: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? OHText("やりたいこと", "願望") : title
            )
        }
        .confirmationDialog(OHText("この項目を削除しますか？", "要刪除此項目嗎？"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(OHText("削除する", "刪除"), role: .destructive) {
                model.deleteWishItem(id: wishID)
                dismiss()
            }
            Button(OHText("キャンセル", "取消"), role: .cancel) {}
        }
        .plusPaywallCover(item: $paywallTrigger)
    }

    // MARK: - Sections

    private var basicCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(OHText("タイトル", "標題"))
                .font(FoamFont.bold(13, relativeTo: .caption))
                .foregroundStyle(FoamTheme.ink.opacity(0.68))

            TextField(OHText("タイトル", "標題"), text: $title, axis: .vertical)
                .font(FoamFont.bold(16, relativeTo: .body))
                .padding(11)
                .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(FoamTheme.ink.opacity(0.10), lineWidth: 1)
                }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(PairWishCategory.allCases) { cat in
                        let selected = category == cat
                        Button {
                            category = cat
                            commitChanges()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: cat.symbolName)
                                    .font(.system(size: 11, weight: .bold))
                                Text(cat.displayName)
                                    .font(FoamFont.bold(12, relativeTo: .caption))
                            }
                            .foregroundStyle(selected ? .white : FoamTheme.ink.opacity(0.78))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(selected ? cat.accentColor : Color.white.opacity(0.84))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .background { cardSurface(seed: 1.5) }
    }

    private var completionAndDateCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $isCompleted) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(OHText("達成済み", "已完成"))
                        .font(FoamFont.bold(15.5, relativeTo: .body))
                    Text(OHText("達成した日を選んで思い出の記録とつなげられます", "選擇完成日期，就能連結到當天的回憶"))
                        .font(FoamFont.regular(12, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.64))
                }
            }
            .tint(category.accentColor)
            .onChange(of: isCompleted) { _, _ in
                commitChanges()
            }

            if isCompleted {
                Divider().overlay(FoamTheme.ink.opacity(0.08))

                DatePicker(
                    OHText("達成した日", "完成日期"),
                    selection: $completedDate,
                    in: ...Date.now,
                    displayedComponents: [.date]
                )
                .datePickerStyle(.compact)
                .environment(\.locale, Locale(identifier: OHText("ja_JP", "zh_Hant_TW")))
                .onChange(of: completedDate) { _, _ in
                    suggestedDayKey = nil
                    commitChanges()
                }

                if let suggestedDayKey, suggestedDayKey != completedDayKey {
                    Button {
                        if let target = parsedDate(fromDayKey: suggestedDayKey) {
                            completedDate = target
                            self.suggestedDayKey = nil
                            commitChanges()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar.badge.clock")
                                .font(.system(size: 12, weight: .bold))
                            Text(OHText("選んだ写真の撮影日（\(MemoryMapPinBuilder.formattedDayTitle(suggestedDayKey))）を達成日にする", "將所選照片的拍攝日期（\(MemoryMapPinBuilder.formattedDayTitle(suggestedDayKey))）設為完成日期"))
                                .font(FoamFont.bold(12, relativeTo: .caption))
                                .multilineTextAlignment(.leading)
                        }
                        .foregroundStyle(FoamTheme.warmAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(FoamTheme.warmAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .background { cardSurface(seed: 2.7) }
    }

    private var linkedPhotosCard: some View {
        let sameDayCandidates = isCompleted
            ? model.photos(forDayKey: completedDayKey).filter { !linkedPhotoIDs.contains($0.id) }
            : []

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(OHText("思い出の写真・動画（\(linkedAttachments.count)件）", "回憶中的照片與影片（\(linkedAttachments.count) 項）"))
                    .font(FoamFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink)
                Spacer()
            }

            MediaTransferProgressBanner()

            if !linkedAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(linkedAttachments) { item in
                            ZStack(alignment: .topTrailing) {
                                Button {
                                    viewerPhotoID = item.id
                                } label: {
                                    mediaThumb(item: item, size: 78)
                                }
                                .buttonStyle(.plain)

                                Button {
                                    linkedPhotoIDs.removeAll { $0 == item.id }
                                    commitChanges()
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(.white)
                                        .frame(width: 20, height: 20)
                                        .background(Color.black.opacity(0.65), in: Circle())
                                }
                                .buttonStyle(.plain)
                                .padding(4)
                                .accessibilityLabel(OHText("紐付けを解除", "取消連結"))
                            }
                        }
                    }
                }
            }

            if !sameDayCandidates.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(OHText("\(MemoryMapPinBuilder.formattedDayTitle(completedDayKey))のアルバムからすぐ追加", "從 \(MemoryMapPinBuilder.formattedDayTitle(completedDayKey)) 的相簿快速加入"))
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.68))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(sameDayCandidates) { candidate in
                                Button {
                                    if !linkedPhotoIDs.contains(candidate.id) {
                                        linkedPhotoIDs.append(candidate.id)
                                        commitChanges()
                                    }
                                } label: {
                                    ZStack(alignment: .bottomTrailing) {
                                        mediaThumb(item: candidate, size: 62)
                                        Image(systemName: "plus.circle.fill")
                                            .font(.system(size: 18, weight: .bold))
                                            .foregroundStyle(.white, category.accentColor)
                                            .padding(3)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    showAlbumPicker = true
                } label: {
                    Label(OHText("アルバムから選ぶ", "從相簿選擇"), systemImage: "photo.on.rectangle")
                        .font(FoamFont.bold(13, relativeTo: .caption))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(FoamCardActionStyle(fullWidth: true))

                MediaPickerButton(destination: .init(fallbackDayKey: completedDayKey, wishID: wishID), onLimit: { paywallTrigger = $0 }) {
                    Label(OHText("カメラロール追加", "從手機照片加入"), systemImage: "plus.circle")
                        .font(FoamFont.bold(13, relativeTo: .caption))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(FoamCardActionStyle(fullWidth: true))
                .disabled(model.mediaImportProgress != nil)
            }
        }
        .padding(14)
        .background { cardSurface(seed: 3.9) }
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(OHText("ひとことメモ（任意）", "簡短筆記（選填）"))
                .font(FoamFont.bold(13, relativeTo: .caption))
                .foregroundStyle(FoamTheme.ink.opacity(0.68))

            TextField(OHText("感想や思い出をメモ…", "寫下感想或回憶⋯"), text: $note, axis: .vertical)
                .lineLimit(2...5)
                .font(FoamFont.regular(14.5, relativeTo: .body))
                .padding(10)
                .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(FoamTheme.ink.opacity(0.10), lineWidth: 1)
                }
        }
        .padding(14)
        .background { cardSurface(seed: 4.8) }
    }

    private var reflectionActionsCard: some View {
        HStack(spacing: 8) {
            if let onOpenDayDate {
                Button {
                    let target = completedDate
                    commitChanges()
                    onOpenDayDate(target)
                    dismiss()
                } label: {
                    Label(OHText("この日の思い出を開く", "開啟當天的回憶"), systemImage: "calendar")
                        .font(FoamFont.bold(13, relativeTo: .caption))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(FoamCardActionStyle(fullWidth: true))
            }

            if let coord = firstValidCoordinate, let onFocusMapCoordinate {
                Button {
                    commitChanges()
                    onFocusMapCoordinate(coord)
                    dismiss()
                } label: {
                    Label(OHText("マップで見る", "在地圖上查看"), systemImage: "map.fill")
                        .font(FoamFont.bold(13, relativeTo: .caption))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(FoamCardActionStyle(fullWidth: true))
            }
        }
        .padding(12)
        .background { cardSurface(seed: 5.5) }
    }

    private func mediaThumb(item: DayPhotoAttachment, size: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let image = model.dayMediaThumbnail(for: item) ?? model.dayPhotoImage(id: item.id) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                FoamTheme.cream.opacity(0.85)
                    .overlay {
                        Image(systemName: item.mediaKind == .video ? "video.fill" : "photo")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(FoamTheme.ink.opacity(0.55))
                    }
            }

            if item.mediaKind == .video {
                Image(systemName: "play.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(Color.black.opacity(0.6), in: Circle())
                    .padding(4)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white, lineWidth: 1.4)
        }
    }

    private func cardSurface(seed: Double) -> some View {
        SoapBubbleSurface(
            cornerStyle: .roundedRect(22),
            prominence: .standard,
            isTogether: model.isTogetherNow,
            seed: seed,
            wobbleScale: 0.25,
            animated: false,
            milkyFillOpacity: 0.88
        )
    }

    private func normalizedOptionalNote(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func loadInitialState() {
        guard !didLoad, let wish = currentWish else { return }
        didLoad = true
        baselineWish = wish
        title = wish.title
        category = wish.category
        isCompleted = wish.isCompleted
        if let dayKey = wish.completedDayKey, let parsed = parsedDate(fromDayKey: dayKey) {
            completedDate = parsed
        } else {
            completedDate = Date.now
        }
        linkedPhotoIDs = wish.linkedPhotoIDs
        note = wish.note ?? ""
    }

    private func reconcileRemoteUpdate(_ updated: PairWishItem?) {
        guard didLoad else { return }
        guard let updated else {
            dismiss()
            return
        }
        guard let base = baselineWish else {
            baselineWish = updated
            return
        }
        guard updated != base else { return }

        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleDirty = trimmedTitle != base.title
        let categoryDirty = category != base.category
        let completionDirty = isCompleted != base.isCompleted
            || (isCompleted && completedDayKey != base.completedDayKey)
        let photosDirty = linkedPhotoIDs != base.linkedPhotoIDs
        let noteDirty = normalizedOptionalNote(note) != base.note

        if !titleDirty { title = updated.title }
        if !categoryDirty { category = updated.category }
        if !completionDirty {
            isCompleted = updated.isCompleted
            if let dayKey = updated.completedDayKey, let parsed = parsedDate(fromDayKey: dayKey) {
                completedDate = parsed
            }
        }
        if !photosDirty {
            linkedPhotoIDs = updated.linkedPhotoIDs
        } else {
            let baseSet = Set(base.linkedPhotoIDs)
            let localSet = Set(linkedPhotoIDs)
            let locallyRemoved = baseSet.subtracting(localSet)
            var merged = updated.linkedPhotoIDs.filter { !locallyRemoved.contains($0) }
            for id in linkedPhotoIDs where !baseSet.contains(id) && !merged.contains(id) {
                merged.append(id)
            }
            linkedPhotoIDs = merged
        }
        if !noteDirty { note = updated.note ?? "" }
        baselineWish = updated
    }

    private func commitChanges() {
        guard didLoad, let current = currentWish else { return }
        let base = baselineWish ?? current
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let titleDirty = trimmed != base.title
        let categoryDirty = category != base.category
        let nextCompletedDayKey = isCompleted ? completedDayKey : nil
        let completionDirty = isCompleted != base.isCompleted
            || (isCompleted && nextCompletedDayKey != base.completedDayKey)
        let photosDirty = linkedPhotoIDs != base.linkedPhotoIDs
        let normalizedNote = normalizedOptionalNote(note)
        let noteDirty = normalizedNote != base.note

        guard titleDirty || categoryDirty || completionDirty || photosDirty || noteDirty else {
            return
        }

        let mergedPhotos: [UUID]
        if photosDirty {
            let baseSet = Set(base.linkedPhotoIDs)
            let localSet = Set(linkedPhotoIDs)
            let locallyRemoved = baseSet.subtracting(localSet)
            var result = current.linkedPhotoIDs.filter { !locallyRemoved.contains($0) }
            for id in linkedPhotoIDs where !baseSet.contains(id) && !result.contains(id) {
                result.append(id)
            }
            mergedPhotos = result
        } else {
            mergedPhotos = current.linkedPhotoIDs
        }

        let saved = model.saveWishItem(
            existingID: wishID,
            title: titleDirty ? trimmed : current.title,
            category: categoryDirty ? category : current.category,
            isCompleted: completionDirty ? isCompleted : current.isCompleted,
            completedDayKey: completionDirty ? nextCompletedDayKey : current.completedDayKey,
            linkedPhotoIDs: mergedPhotos,
            note: noteDirty ? normalizedNote : current.note
        )
        if let saved {
            baselineWish = saved
            title = saved.title
            category = saved.category
            isCompleted = saved.isCompleted
            if let dayKey = saved.completedDayKey, let parsed = parsedDate(fromDayKey: dayKey) {
                completedDate = parsed
            }
            linkedPhotoIDs = saved.linkedPhotoIDs
            note = saved.note ?? ""
        }
    }

    private func parsedDate(fromDayKey dayKey: String) -> Date? {
        let parts = dayKey.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else {
            return nil
        }
        return CalendarDateValue(year: y, month: m, day: d).toDate()
    }
}

private struct ViewerIDBox: Identifiable {
    let id: UUID
}

private struct WishAlbumPhotoPickerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @Binding var selectedPhotoIDs: [UUID]
    let onNewlySelected: (DayPhotoAttachment) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    var body: some View {
        let items = model.allMediaAttachments

        NavigationStack {
            ZStack {
                FoamTheme.sky(together: model.isTogetherNow).ignoresSafeArea()
                FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true).ignoresSafeArea()

                if items.isEmpty {
                    Text(OHText("アルバムにまだ写真・動画がありません", "相簿裡還沒有照片或影片"))
                        .font(FoamFont.bold(15, relativeTo: .subheadline))
                        .foregroundStyle(FoamTheme.ink.opacity(0.68))
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 4) {
                            ForEach(items) { item in
                                let selected = selectedPhotoIDs.contains(item.id)
                                Button {
                                    if let idx = selectedPhotoIDs.firstIndex(of: item.id) {
                                        selectedPhotoIDs.remove(at: idx)
                                    } else {
                                        selectedPhotoIDs.append(item.id)
                                        onNewlySelected(item)
                                    }
                                } label: {
                                    ZStack(alignment: .topTrailing) {
                                        GeometryReader { geo in
                                            Group {
                                                if let image = model.dayMediaThumbnail(for: item) ?? model.dayPhotoImage(id: item.id) {
                                                    Image(uiImage: image)
                                                        .resizable()
                                                        .scaledToFill()
                                                } else {
                                                    FoamTheme.cream.opacity(0.8)
                                                }
                                            }
                                            .frame(width: geo.size.width, height: geo.size.width)
                                            .clipped()
                                        }
                                        .aspectRatio(1, contentMode: .fit)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay {
                                            if selected {
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .strokeBorder(FoamTheme.warmAccent, lineWidth: 3)
                                            }
                                        }

                                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                            .font(.system(size: 19, weight: .bold))
                                            .foregroundStyle(selected ? FoamTheme.warmAccent : .white, .white)
                                            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                                            .padding(6)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .navigationTitle(OHText("アルバムから選ぶ", "從相簿選擇"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(OHText("完了", "完成")) { dismiss() }
                        .fontWeight(.bold)
                }
            }
        }
        .preferredColorScheme(.light)
        .font(FoamFont.medium(16))
        .foregroundStyle(FoamTheme.ink)
    }
}
