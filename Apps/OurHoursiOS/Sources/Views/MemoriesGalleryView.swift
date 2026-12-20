import OurHoursCore
import SwiftUI

private enum GalleryFilter: CaseIterable, Identifiable {
    case all
    case photos
    case videos
    case noLocation

    var id: Self { self }

    var title: String {
        switch self {
        case .all: OHText("すべて", "全部")
        case .photos: OHText("写真", "照片")
        case .videos: OHText("動画", "影片")
        case .noLocation: OHText("場所なし", "無地點")
        }
    }

    var symbolName: String {
        switch self {
        case .all: "square.grid.2x2.fill"
        case .photos: "photo.fill"
        case .videos: "video.fill"
        case .noLocation: "mappin.slash"
        }
    }
}

private struct GalleryMonthSection: Identifiable {
    let id: String
    let title: String
    let items: [DayPhotoAttachment]
}

private struct GalleryViewerRoute: Identifiable {
    let id = UUID()
    let initialPhotoID: UUID
    let albumPhotoIDs: [UUID]
}

struct MemoriesGalleryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding var isTabBarCollapsed: Bool
    let onFocusMapCoordinate: (GeoCoordinate) -> Void
    let onOpenDayDate: (Date) -> Void

    @State private var filter: GalleryFilter = .all
    @State private var viewerRoute: GalleryViewerRoute?
    @State private var editingLocationPhoto: DayPhotoAttachment?
    @State private var editingTagsPhoto: DayPhotoAttachment?
    @State private var selectedPlanRoute: PlanDetailRoute?
    @State private var selectedDayKeyFilter: String? = nil
    @State private var selectedTagFilter: String? = nil
    @State private var pendingMapCoordinateAfterPlan: GeoCoordinate?
    @State private var paywallTrigger: PlusPaywallTrigger?

    private var allItems: [DayPhotoAttachment] {
        model.allMediaAttachments
    }

    private var dayScopedItems: [DayPhotoAttachment] {
        guard let selectedDayKeyFilter else { return allItems }
        return model.photos(forDayKey: selectedDayKeyFilter)
    }

    private var availableTags: [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for item in dayScopedItems {
            for tag in item.tags {
                counts[tag, default: 0] += 1
            }
        }
        return counts.map { (tag: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.tag.localizedStandardCompare(rhs.tag) == .orderedAscending
            }
    }

    private var filteredItems: [DayPhotoAttachment] {
        let base: [DayPhotoAttachment] = switch filter {
        case .all: dayScopedItems
        case .photos: dayScopedItems.filter { $0.mediaKind == .photo }
        case .videos: dayScopedItems.filter { $0.mediaKind == .video }
        case .noLocation: dayScopedItems.filter { $0.coordinate == nil }
        }
        guard let selectedTagFilter else { return base }
        return base.filter { $0.tags.contains(selectedTagFilter) }
    }

    private var monthSections: [GalleryMonthSection] {
        var order: [String] = []
        var grouped: [String: [DayPhotoAttachment]] = [:]
        for item in filteredItems {
            let monthKey = String(item.dayKey.prefix(7))
            if grouped[monthKey] == nil {
                order.append(monthKey)
                grouped[monthKey] = []
            }
            grouped[monthKey]?.append(item)
        }
        return order.compactMap { key in
            guard let items = grouped[key], !items.isEmpty else { return nil }
            return GalleryMonthSection(id: key, title: formattedMonthTitle(key), items: items)
        }
    }

    private func count(for filter: GalleryFilter) -> Int {
        switch filter {
        case .all: dayScopedItems.count
        case .photos: dayScopedItems.count { $0.mediaKind == .photo }
        case .videos: dayScopedItems.count { $0.mediaKind == .video }
        case .noLocation: dayScopedItems.count { $0.coordinate == nil }
        }
    }

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 3)

    var body: some View {
        let items = filteredItems
        let plans = model.allPlanEvents
        let importing = model.mediaImportProgress != nil

        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(OHText("アルバム", "相簿"))
                        .font(FoamFont.bold(22, relativeTo: .title2))
                        .foregroundStyle(FoamTheme.ink)
                    Text(OHText("\(items.count)件", "\(items.count) 項"))
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.warmAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.84), in: Capsule())

                    if !model.isPlusActive {
                        let used = model.currentAlbumPhotoCount
                        let limit = PlusFeatureLimits.freePhotoLimit
                        let nearLimit = used >= limit - 20
                        Button {
                            paywallTrigger = .photoLimit
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: nearLimit ? "lock.fill" : "photo.stack")
                                    .font(.system(size: 10, weight: .bold))
                                Text(OHText("写真 \(used)/\(limit)", "照片 \(used)/\(limit)"))
                                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                            }
                            .foregroundStyle(nearLimit ? Color.white : FoamTheme.ink.opacity(0.76))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                nearLimit ? AnyShapeStyle(FoamTheme.warmAccent) : AnyShapeStyle(Color.white.opacity(0.76)),
                                in: Capsule()
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(OHText("無料の写真枠 \(limit)枚中 \(used)枚使用。クリックして OurHours Plus を確認", "免費照片額度共 \(limit) 張，已使用 \(used) 張。點一下查看 OurHours Plus"))
                    }

                    Spacer(minLength: 4)

                    MediaPickerButton(destination: .init(dayKey: selectedDayKeyFilter), onLimit: { paywallTrigger = $0 }) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 11.5, weight: .bold))
                            Text(OHText("追加", "新增"))
                                .font(FoamFont.bold(12, relativeTo: .caption))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(FoamTheme.ink, in: Capsule())
                    }
                    .disabled(importing)
                }
                .padding(.trailing, 58)

                if !allItems.isEmpty {
                    filterChipsRow
                    if !availableTags.isEmpty {
                        tagFilterRow
                    }
                }

                if let selectedDayKeyFilter {
                    HStack(spacing: 6) {
                        Image(systemName: "calendar")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(FoamTheme.warmAccent)
                        Text(OHText("\(MemoryMapPinBuilder.formattedDayTitle(selectedDayKeyFilter))の写真・動画のみ", "只顯示 \(MemoryMapPinBuilder.formattedDayTitle(selectedDayKeyFilter)) 的照片與影片"))
                            .font(FoamFont.bold(12, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink)
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                                self.selectedDayKeyFilter = nil
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(FoamTheme.ink.opacity(0.45))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(OHText("日付の絞り込みを解除", "清除日期篩選條件"))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.88), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(Color.white, lineWidth: 1)
                    }
                }

                PhotoLibraryExportButton(photos: allItems, partnersOnly: true)
                MediaTransferProgressBanner()
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            if allItems.isEmpty {
                if !plans.isEmpty {
                    tripAlbumsShelf(plans: plans)
                        .padding(.top, 4)
                }
                Spacer(minLength: 0)
                emptyStateCard(
                    title: OHText("まだ写真や動画がありません", "還沒有照片或影片"),
                    message: OHText("アルバムから選ぶか、カレンダーの日別の思い出から写真・動画を追加できます。", "可以從相簿中選取照片與影片，也可以在行事曆中開啟當天的回憶來新增。"),
                    showsPicker: true
                )
                .padding(.horizontal, 18)
                Spacer(minLength: 0)
            } else if items.isEmpty {
                if !plans.isEmpty {
                    tripAlbumsShelf(plans: plans)
                        .padding(.top, 4)
                }
                Spacer(minLength: 0)
                emptyStateCard(
                    title: OHText("この条件の写真・動画はありません", "沒有符合條件的照片或影片"),
                    message: OHText("フィルタを「すべて」に戻すと、保存済みの思い出を見られます。", "將篩選條件改回「全部」，就能看到已儲存的回憶。"),
                    showsPicker: false
                )
                .padding(.horizontal, 18)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        if !plans.isEmpty {
                            tripAlbumsShelf(plans: plans)
                        }

                        ForEach(monthSections) { section in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(section.title)
                                        .font(FoamFont.bold(16, relativeTo: .headline))
                                        .foregroundStyle(FoamTheme.ink)
                                    Text(OHText("\(section.items.count)件", "\(section.items.count) 項"))
                                        .font(FoamFont.bold(11.5, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.ink.opacity(0.55))
                                }
                                .padding(.horizontal, 16)

                                LazyVGrid(columns: gridColumns, spacing: 3) {
                                    ForEach(section.items) { item in
                                        galleryTile(item: item, orderedIDs: items.map(\.id))
                                    }
                                }
                                .padding(.horizontal, 10)
                            }
                        }
                    }
                    .padding(.top, 4)
                    .padding(.bottom, 108)
                }
                .refreshable {
                    await model.refreshPairSyncFromUserPull()
                }
                .tabBarScrollCollapse(isCollapsed: $isTabBarCollapsed)
            }
        }
        .onChange(of: filter) { _, _ in
            expandTabBar()
        }
        .onChange(of: selectedDayKeyFilter) { _, _ in
            expandTabBar()
        }
        .onChange(of: selectedTagFilter) { _, _ in
            expandTabBar()
        }
        .onChange(of: availableTags.map(\.tag)) { _, tags in
            if let selectedTagFilter, !tags.contains(selectedTagFilter) {
                self.selectedTagFilter = nil
            }
        }
        .onChange(of: items.isEmpty) { _, isEmpty in
            if isEmpty {
                expandTabBar()
            }
        }
        .fullScreenCover(item: $viewerRoute) { route in
            DayPhotoViewerSheet(
                dayKey: nil,
                initialPhotoID: route.initialPhotoID,
                albumPhotoIDs: route.albumPhotoIDs,
                onFocusMapCoordinate: onFocusMapCoordinate,
                onOpenDayDetail: nil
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
        .fullScreenCover(item: $selectedPlanRoute, onDismiss: {
            if let coord = pendingMapCoordinateAfterPlan {
                pendingMapCoordinateAfterPlan = nil
                onFocusMapCoordinate(coord)
            }
        }) { route in
            TripAlbumGallerySheet(
                planID: route.id,
                onFocusMapCoordinate: { coord in
                    pendingMapCoordinateAfterPlan = coord
                }
            )
        }
        .plusPaywallCover(item: $paywallTrigger)
    }

    @ViewBuilder
    private func tripAlbumsShelf(plans: [PairPlanEvent]) -> some View {
        let todayKey = EncounterCalendarAggregator.dayKey(for: .now)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(OHText("旅行・イベント", "旅行與活動"))
                    .font(FoamFont.bold(16, relativeTo: .headline))
                    .foregroundStyle(FoamTheme.ink)
                Text(OHText("\(plans.count)件", "\(plans.count) 項"))
                    .font(FoamFont.bold(11.5, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink.opacity(0.55))
                Spacer()
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(plans) { plan in
                        tripCoverCard(plan: plan, todayKey: todayKey)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private func tripCoverCard(plan: PairPlanEvent, todayKey: String) -> some View {
        let media = model.mediaAttachments(for: plan)
        let coverImage = media.first.flatMap { model.dayMediaThumbnail(for: $0) }
        let status = plan.lifecycleStatus(asOfDayKey: todayKey)
        let badgeLabel: String = switch status {
        case .upcoming:
            if let days = plan.daysUntilStart(asOfDayKey: todayKey) {
                days <= 1 ? OHText("明日", "明天") : OHText("あと\(days)日", "還有 \(days) 天")
            } else {
                OHText("予定", "行程")
            }
        case .ongoing: OHText("開催中", "進行中")
        case .past: OHText("\(media.count)枚", "\(media.count) 項")
        }

        Button {
            selectedPlanRoute = PlanDetailRoute(id: plan.id)
        } label: {
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let coverImage {
                        Image(uiImage: coverImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        LinearGradient(
                            colors: plan.icon.gradientColors,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .overlay {
                            Image(systemName: plan.icon.symbolName)
                                .font(.system(size: 30, weight: .bold))
                                .foregroundStyle(.white.opacity(0.38))
                                .offset(x: 34, y: -16)
                        }
                    }
                }
                .frame(width: 158, height: 116)
                .clipped()

                LinearGradient(
                    colors: [Color.black.opacity(0.02), Color.black.opacity(0.68)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: plan.icon.symbolName)
                            .font(.system(size: 10, weight: .bold))
                        Text(badgeLabel)
                            .font(FoamFont.bold(10.5, relativeTo: .caption2))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        status == .upcoming || status == .ongoing
                            ? plan.icon.accentColor.opacity(0.92)
                            : Color.black.opacity(0.42),
                        in: Capsule()
                    )

                    Spacer(minLength: 4)

                    Text(plan.title)
                        .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(plan.formattedDateRange)
                        .font(FoamFont.medium(10.5, relativeTo: .caption2))
                        .foregroundStyle(.white.opacity(0.86))
                        .lineLimit(1)
                }
                .padding(10)
            }
            .frame(width: 158, height: 116)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.92), lineWidth: 1.5)
            }
            .shadow(color: FoamTheme.ink.opacity(0.12), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }

    private var filterChipsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(GalleryFilter.allCases) { item in
                    let selected = filter == item
                    let itemCount = count(for: item)
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                            filter = item
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: item.symbolName)
                                .font(.system(size: 11, weight: .bold))
                            Text("\(item.title) (\(itemCount))")
                                .font(FoamFont.bold(12, relativeTo: .caption))
                        }
                        .foregroundStyle(selected ? .white : FoamTheme.ink.opacity(0.80))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(selected ? FoamTheme.ink : Color.white.opacity(0.86))
                                .overlay {
                                    if !selected {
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

    private var tagFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                        selectedTagFilter = nil
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "tag.fill")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(OHText("すべて", "全部"))
                            .font(FoamFont.bold(11.5, relativeTo: .caption))
                    }
                    .foregroundStyle(selectedTagFilter == nil ? .white : FoamTheme.ink.opacity(0.78))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(selectedTagFilter == nil ? FoamTheme.warmAccent : Color.white.opacity(0.84))
                            .overlay {
                                if selectedTagFilter != nil {
                                    Capsule().strokeBorder(Color.white, lineWidth: 1)
                                }
                            }
                    )
                }
                .buttonStyle(.plain)

                ForEach(availableTags, id: \.tag) { entry in
                    let isSelected = selectedTagFilter == entry.tag
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                            selectedTagFilter = isSelected ? nil : entry.tag
                        }
                    } label: {
                        Text("#\(entry.tag) (\(entry.count))")
                            .font(FoamFont.bold(11.5, relativeTo: .caption))
                            .foregroundStyle(isSelected ? .white : FoamTheme.ink.opacity(0.80))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(isSelected ? FoamTheme.warmAccent : Color.white.opacity(0.84))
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

    @ViewBuilder
    private func galleryTile(item: DayPhotoAttachment, orderedIDs: [UUID]) -> some View {
        Button {
            viewerRoute = GalleryViewerRoute(initialPhotoID: item.id, albumPhotoIDs: orderedIDs)
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let image = model.dayMediaThumbnail(for: item) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            Color.white.opacity(0.68)
                            ProgressView()
                                .controlSize(.small)
                                .tint(FoamTheme.ink.opacity(0.62))
                        }
                    }
                }
                .clipped()
                .overlay(alignment: .topLeading) {
                    if let firstTag = item.tags.first {
                        let extra = item.tags.count > 1 ? " +\(item.tags.count - 1)" : ""
                        Text("#\(firstTag)\(extra)")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(Color.black.opacity(0.56), in: Capsule())
                            .padding(5)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if model.isMediaUploading(id: item.id) {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(.white)
                            .padding(4)
                            .background(Color.black.opacity(0.56), in: Circle())
                            .padding(5)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    if item.mediaKind == .video {
                        HStack(spacing: 3) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 8.5, weight: .bold))
                            if let sec = item.durationSeconds {
                                Text(formattedDuration(sec))
                                    .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                            }
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2.5)
                        .background(Color.black.opacity(0.62), in: Capsule())
                        .padding(5)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if item.coordinate != nil {
                        Image(systemName: "mappin.circle.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(FoamTheme.warmAccent, Color.white)
                            .shadow(color: FoamTheme.ink.opacity(0.24), radius: 2, y: 1)
                            .padding(5)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.locationName ?? (item.mediaKind == .video ? OHText("動画", "影片") : OHText("写真", "照片")))
        .contextMenu {
            Button {
                editingTagsPhoto = item
            } label: {
                Label(OHText("タグを編集", "編輯標籤"), systemImage: "tag")
            }
            Button {
                editingLocationPhoto = item
            } label: {
                Label(item.coordinate == nil ? OHText("場所を検索してつける", "搜尋並加入地點") : OHText("店舗・位置を調整", "調整店家或位置"), systemImage: "mappin.and.ellipse")
            }
            Button {
                withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                    selectedDayKeyFilter = item.dayKey
                }
            } label: {
                Label(OHText("\(MemoryMapPinBuilder.formattedDayTitle(item.dayKey))の写真だけ見る", "只看 \(MemoryMapPinBuilder.formattedDayTitle(item.dayKey)) 的照片與影片"), systemImage: "calendar")
            }
            if let coord = item.coordinate {
                Button {
                    onFocusMapCoordinate(coord)
                } label: {
                    Label(OHText("地図で見る", "在地圖上查看"), systemImage: "map.fill")
                }
            }
            if !model.allPlanEvents.isEmpty {
                Menu {
                    ForEach(model.allPlanEvents) { plan in
                        let linked = !PairPlanAlbumResolver.mediaAttachments(for: plan, in: [item], pairID: item.pairID).isEmpty
                        Button {
                            model.setPlanLinked(id: item.id, planID: plan.id, linked: !linked)
                        } label: {
                            if linked {
                                Label(plan.title, systemImage: "checkmark")
                            } else {
                                Text(plan.title)
                            }
                        }
                    }
                } label: {
                    Label(OHText("旅行・イベントアルバム", "旅行與活動相簿"), systemImage: "folder")
                }
            }
            Button(role: .destructive) {
                model.deleteDayPhoto(id: item.id)
            } label: {
                Label(OHText("削除", "刪除"), systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private func emptyStateCard(title: String, message: String, showsPicker: Bool) -> some View {
        let importing = model.mediaImportProgress != nil
        VStack(spacing: 12) {
            Image(systemName: showsPicker ? "photo.on.rectangle.angled" : "line.3.horizontal.decrease.circle")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(FoamTheme.ink.opacity(0.70))
            Text(title)
                .font(FoamFont.bold(17, relativeTo: .headline))
                .foregroundStyle(FoamTheme.ink)
            Text(message)
                .font(FoamFont.regular(13, relativeTo: .footnote))
                .foregroundStyle(FoamTheme.ink.opacity(0.68))
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            if showsPicker {
                MediaPickerButton(destination: .init(dayKey: selectedDayKeyFilter), onLimit: { paywallTrigger = $0 }) {
                    Label(OHText("写真・動画を追加", "新增照片與影片"), systemImage: "plus")
                        .font(FoamFont.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(FoamTheme.ink, in: Capsule())
                }
                .disabled(importing)
            } else {
                Button(OHText("すべて表示", "顯示全部")) {
                    filter = .all
                    selectedDayKeyFilter = nil
                    selectedTagFilter = nil
                }
                .buttonStyle(FoamCardActionStyle(fullWidth: false))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(24),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 4.8,
                wobbleScale: 0.35,
                animated: false
            )
        }
        .shadow(color: FoamTheme.ink.opacity(0.10), radius: 10, y: 3)
        .padding(.bottom, 96)
    }

    private func expandTabBar() {
        guard isTabBarCollapsed else { return }
        if reduceMotion {
            isTabBarCollapsed = false
        } else {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                isTabBarCollapsed = false
            }
        }
    }

    private func formattedMonthTitle(_ monthKey: String) -> String {
        let parts = monthKey.split(separator: "-")
        guard parts.count == 2, let year = Int(parts[0]), let month = Int(parts[1]) else {
            return monthKey
        }
        return "\(year)年\(month)月"
    }

    private func formattedDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func parsedDate(fromDayKey dayKey: String) -> Date {
        let parts = dayKey.split(separator: "-")
        if parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) {
            return CalendarDateValue(year: y, month: m, day: d).toDate()
        }
        return .now
    }
}
