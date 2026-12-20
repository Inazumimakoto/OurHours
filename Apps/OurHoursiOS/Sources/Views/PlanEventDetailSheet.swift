import OurHoursCore
import SwiftUI

struct PlanDetailRoute: Identifiable, Equatable {
    let id: UUID
}

private struct PlanViewerRoute: Identifiable {
    let id = UUID()
    let initialPhotoID: UUID
    let albumPhotoIDs: [UUID]
}

private struct PlanChecklistComposerRoute: Identifiable {
    let id = UUID()
    let kind: PairPlanChecklistKind
}

struct PlanEventDetailSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let planID: UUID
    var onFocusMapCoordinate: ((GeoCoordinate) -> Void)? = nil
    var onOpenDayDate: ((Date) -> Void)? = nil

    @State private var showEditSheet = false
    @State private var composerRoute: PlanChecklistComposerRoute?
    @State private var selectedMediaDayFilter: String? = nil
    @State private var viewerRoute: PlanViewerRoute?
    @State private var editingLocationPhoto: DayPhotoAttachment?
    @State private var editingTagsPhoto: DayPhotoAttachment?
    @State private var pendingMapCoordinateAfterViewer: GeoCoordinate?
    @State private var paywallTrigger: PlusPaywallTrigger?

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 3)

    var body: some View {
        let plan = model.planEvent(id: planID)

        ZStack {
            FoamTheme.sky(together: model.isTogetherNow)
                .ignoresSafeArea()
            FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true)
                .ignoresSafeArea()

            if let plan {
                let media = model.mediaAttachments(for: plan)
                let places = model.placeTags(for: plan)
                let recordedSeconds = model.recordedSeconds(for: plan)

                VStack(spacing: 0) {
                    topBar(plan: plan)
                        .padding(.horizontal, 18)
                        .padding(.top, 10)
                        .padding(.bottom, 8)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            heroCard(plan: plan, mediaCount: media.count, placeCount: places.count, recordedSeconds: recordedSeconds)

                            checklistCard(plan: plan, kind: .todo)

                            checklistCard(plan: plan, kind: .packing)

                            if !places.isEmpty {
                                placesSection(places: places)
                            }

                            mediaSection(plan: plan, allMedia: media)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 40)
                    }
                    .refreshable {
                        await model.refreshPairSyncFromUserPull()
                    }
                }
            } else {
                Color.clear.onAppear {
                    dismiss()
                }
            }
        }
        .font(FoamFont.medium(16))
        .foregroundStyle(FoamTheme.ink)
        .preferredColorScheme(.light)
        .sheet(isPresented: $showEditSheet) {
            if let plan {
                PlanEventEditorSheet(
                    existingPlan: plan,
                    onDeleted: { dismiss() }
                )
            }
        }
        .sheet(item: $composerRoute) { route in
            if let plan {
                PlanChecklistComposerSheet(
                    planTitle: plan.title,
                    target: .persisted(planID: plan.id),
                    initialKind: route.kind
                )
            }
        }
        .fullScreenCover(item: $viewerRoute, onDismiss: {
            if let coord = pendingMapCoordinateAfterViewer {
                pendingMapCoordinateAfterViewer = nil
                dismiss()
                onFocusMapCoordinate?(coord)
            }
        }) { route in
            DayPhotoViewerSheet(
                dayKey: nil,
                initialPhotoID: route.initialPhotoID,
                albumPhotoIDs: route.albumPhotoIDs,
                headerTitle: plan?.title,
                onFocusMapCoordinate: { coord in
                    pendingMapCoordinateAfterViewer = coord
                },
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
        .plusPaywallCover(item: $paywallTrigger)
    }

    @ViewBuilder
    private func topBar(plan: PairPlanEvent) -> some View {
        HStack {
            FoamRoundIconButton(accessibilityLabel: OHText("戻る", "返回")) {
                dismiss()
            } icon: {
                FoamChevronIcon(direction: -1)
            }

            Spacer(minLength: 8)

            Text(plan.title)
                .font(FoamFont.bold(16, relativeTo: .headline))
                .foregroundStyle(FoamTheme.ink)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button {
                showEditSheet = true
            } label: {
                Text(OHText("編集", "編輯"))
                    .font(FoamFont.bold(13, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink)
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(Color.white.opacity(0.84), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(Color.white, lineWidth: 1)
                    }
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func heroCard(
        plan: PairPlanEvent,
        mediaCount: Int,
        placeCount: Int,
        recordedSeconds: TimeInterval
    ) -> some View {
        let todayKey = EncounterCalendarAggregator.dayKey(for: .now)
        let status = plan.lifecycleStatus(asOfDayKey: todayKey)
        let statusBadge: (text: String, tint: Color) = switch status {
        case .upcoming:
            if let days = plan.daysUntilStart(asOfDayKey: todayKey) {
                (days <= 1 ? OHText("予定 · 明日", "行程 · 明天") : OHText("予定 · あと\(days)日", "行程 · 還有 \(days) 天"), plan.icon.accentColor)
            } else {
                (OHText("予定", "行程"), plan.icon.accentColor)
            }
        case .ongoing:
            (OHText("いま開催中", "進行中"), FoamTheme.warmAccent)
        case .past:
            (OHText("おもいで", "回憶"), FoamTheme.ink.opacity(0.68))
        }

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: plan.icon.gradientColors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 48, height: 48)
                    Image(systemName: plan.icon.symbolName)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(.white)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(plan.formattedDateRange)
                            .font(FoamFont.bold(13, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.74))
                        if plan.spanDayCount > 1 {
                            Text(OHText("(\(plan.spanDayCount)日間)", "（共 \(plan.spanDayCount) 天）"))
                                .font(FoamFont.bold(11.5, relativeTo: .caption2))
                                .foregroundStyle(FoamTheme.ink.opacity(0.55))
                        }
                    }

                    Text(plan.title)
                        .font(FoamFont.bold(20, relativeTo: .title3))
                        .foregroundStyle(FoamTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Text(statusBadge.text)
                    .font(FoamFont.bold(11.5, relativeTo: .caption2))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(statusBadge.tint, in: Capsule())
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if recordedSeconds > 0 {
                        statPill(icon: "clock.fill", text: OHText("いっしょに \(FoamTheme.duration(recordedSeconds))", "相處時間 \(FoamTheme.duration(recordedSeconds))"), tint: FoamTheme.warmAccent)
                    }
                    statPill(icon: "photo.on.rectangle", text: OHText("写真・動画 \(mediaCount)件", "照片與影片 \(mediaCount) 項"), tint: plan.icon.accentColor)
                    if placeCount > 0 {
                        statPill(icon: "mappin.and.ellipse", text: OHText("場所 \(placeCount)件", "地點 \(placeCount) 處"), tint: FoamTheme.warmAccent)
                    }
                }
            }

            if let memo = plan.memo, !memo.isEmpty {
                Text(memo)
                    .font(FoamFont.regular(14, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink.opacity(0.84))
                    .lineSpacing(3)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(24),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 4.1,
                wobbleScale: 0.25,
                animated: false,
                milkyFillOpacity: 0.84
            )
        }
        .shadow(color: FoamTheme.ink.opacity(0.08), radius: 8, y: 3)
    }

    @ViewBuilder
    private func checklistCard(plan: PairPlanEvent, kind: PairPlanChecklistKind) -> some View {
        let items = kind == .todo ? plan.todoItems : plan.packingItems
        let doneCount = items.count { $0.isDone }
        let tint: Color = kind == .todo ? FoamTheme.warmAccent : Color(red: 0.24, green: 0.56, blue: 0.92)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(kind == .todo ? OHText("やりたいこと", "想做的事") : OHText("持ち物リスト", "攜帶物品清單"), systemImage: kind.symbolName)
                    .font(FoamFont.bold(14.5, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink)

                if !items.isEmpty {
                    Text("\(doneCount) / \(items.count)")
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(doneCount == items.count ? tint : FoamTheme.ink.opacity(0.58))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.72), in: Capsule())
                }

                Spacer()

                Button {
                    composerRoute = PlanChecklistComposerRoute(kind: kind)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(OHText("追加", "新增"))
                            .font(FoamFont.bold(11.5, relativeTo: .caption2))
                    }
                    .foregroundStyle(tint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.86), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(Color.white, lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }

            if items.isEmpty {
                Button {
                    composerRoute = PlanChecklistComposerRoute(kind: kind)
                } label: {
                    Text(kind == .todo ? OHText("「+ 追加」からやりたいことを追加できます", "點「＋ 新增」加入想做的事") : OHText("「+ 追加」から持ち物を追加できます", "點「＋ 新增」加入要帶的物品"))
                        .font(FoamFont.regular(12.5, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.54))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            } else {
                VStack(spacing: 8) {
                    ForEach(items) { item in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            model.togglePlanChecklistItem(planID: plan.id, itemID: item.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(item.isDone ? tint : FoamTheme.ink.opacity(0.32))
                                Text(item.title)
                                    .font(FoamFont.medium(14.5, relativeTo: .subheadline))
                                    .foregroundStyle(item.isDone ? FoamTheme.ink.opacity(0.46) : FoamTheme.ink)
                                    .strikethrough(item.isDone)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(22),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: kind == .todo ? 5.5 : 6.7,
                wobbleScale: 0.25,
                animated: false,
                milkyFillOpacity: 0.80
            )
        }
    }

    @ViewBuilder
    private func placesSection(places: [DayPlaceTag]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(OHText("訪れた場所", "去過的地方"))
                .font(FoamFont.bold(15, relativeTo: .subheadline))
                .foregroundStyle(FoamTheme.ink)
                .padding(.horizontal, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(places) { tag in
                        Button {
                            if let coord = tag.coordinate, coord.isValid {
                                dismiss()
                                onFocusMapCoordinate?(coord)
                            } else {
                                let date = PairPlanEvent.dayKeyDate(tag.dayKey) ?? .now
                                dismiss()
                                onOpenDayDate?(date)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: tag.coordinate?.isValid == true ? "mappin.circle.fill" : "mappin")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(FoamTheme.warmAccent)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(tag.name)
                                        .font(FoamFont.bold(12.5, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.ink)
                                    Text(shortMonthDayTitle(tag.dayKey))
                                        .font(FoamFont.regular(10, relativeTo: .caption2))
                                        .foregroundStyle(FoamTheme.ink.opacity(0.55))
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.84), in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(Color.white, lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func mediaSection(plan: PairPlanEvent, allMedia: [DayPhotoAttachment]) -> some View {
        let importing = model.mediaImportProgress != nil
        let todayKey = EncounterCalendarAggregator.dayKey(for: .now)
        let status = plan.lifecycleStatus(asOfDayKey: todayKey)
        let dayKeys = availableDayKeys(for: plan, media: allMedia)
        let filtered = selectedMediaDayFilter.map { dayKey in allMedia.filter { $0.visibleDayKeys.contains(dayKey) } } ?? allMedia

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(OHText("写真・動画", "照片與影片"))
                    .font(FoamFont.bold(15.5, relativeTo: .headline))
                    .foregroundStyle(FoamTheme.ink)
                Text(OHText("\(filtered.count)件", "\(filtered.count) 項"))
                    .font(FoamFont.bold(12, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink.opacity(0.58))

                Spacer()

                MediaPickerButton(destination: .init(dayKey: selectedMediaDayFilter, planID: plan.id, fallbackDayKey: plan.startDayKey), onLimit: { paywallTrigger = $0 }) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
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

            if dayKeys.count > 1 || selectedMediaDayFilter != nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        dayFilterChip(title: OHText("すべて (\(allMedia.count))", "全部（\(allMedia.count)）"), isSelected: selectedMediaDayFilter == nil) {
                            selectedMediaDayFilter = nil
                        }
                        ForEach(dayKeys, id: \.self) { dayKey in
                            let count = allMedia.count { $0.visibleDayKeys.contains(dayKey) }
                            dayFilterChip(
                                title: count > 0 ? "\(shortMonthDayTitle(dayKey)) (\(count))" : shortMonthDayTitle(dayKey),
                                isSelected: selectedMediaDayFilter == dayKey
                            ) {
                                selectedMediaDayFilter = (selectedMediaDayFilter == dayKey) ? nil : dayKey
                            }
                        }
                    }
                }
            }

            PhotoLibraryExportButton(photos: allMedia, plan: plan)
            MediaTransferProgressBanner()

            if filtered.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: status == .upcoming ? "sparkles" : "photo.on.rectangle.angled")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(plan.icon.accentColor)
                    Text(
                        selectedMediaDayFilter != nil
                            ? OHText("この日の写真・動画はありません", "當天沒有照片或影片")
                            : (status == .upcoming ? OHText("予定日が近づいたら写真が増えていきます", "隨著行程日期接近，這裡會陸續出現照片") : OHText("この期間の写真・動画がまだありません", "這段期間還沒有照片或影片"))
                    )
                        .font(FoamFont.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(FoamTheme.ink)
                    if selectedMediaDayFilter != nil {
                        Button(OHText("すべて表示", "顯示全部")) {
                            selectedMediaDayFilter = nil
                        }
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                    } else {
                        Text(OHText("「+ 追加」からこのアルバムに直接写真や動画を追加したり、\(plan.formattedDateRange)に撮影・追加すると自動でまとまります。", "點「＋ 新增」就能直接把照片或影片加入這本相簿。在 \(plan.formattedDateRange) 拍攝並加入的照片和影片也會自動整理到這裡。"))
                            .font(FoamFont.regular(12.5, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.68))
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .background {
                    SoapBubbleSurface(
                        cornerStyle: .roundedRect(22),
                        prominence: .standard,
                        isTogether: model.isTogetherNow,
                        seed: 7.2,
                        wobbleScale: 0.25,
                        animated: false,
                        milkyFillOpacity: 0.78
                    )
                }
            } else {
                LazyVGrid(columns: gridColumns, spacing: 3) {
                    ForEach(filtered) { item in
                        mediaTile(item: item, plan: plan, orderedIDs: filtered.map(\.id))
                    }
                }
            }
        }
    }

    private func dayFilterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(FoamFont.bold(11.5, relativeTo: .caption2))
                .foregroundStyle(isSelected ? .white : FoamTheme.ink.opacity(0.80))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(isSelected ? FoamTheme.ink : Color.white.opacity(0.86))
                        .overlay {
                            if !isSelected {
                                Capsule().strokeBorder(Color.white, lineWidth: 1)
                            }
                        }
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func mediaTile(item: DayPhotoAttachment, plan: PairPlanEvent, orderedIDs: [UUID]) -> some View {
        Button {
            viewerRoute = PlanViewerRoute(initialPhotoID: item.id, albumPhotoIDs: orderedIDs)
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
            if let coord = item.coordinate, let onFocusMapCoordinate {
                Button {
                    dismiss()
                    onFocusMapCoordinate(coord)
                } label: {
                    Label(OHText("地図で見る", "在地圖上查看"), systemImage: "map.fill")
                }
            }
            Button {
                model.setPlanLinked(id: item.id, planID: plan.id, linked: false)
            } label: {
                Label(OHText("このアルバムから外す", "從這本相簿移除"), systemImage: "folder.badge.minus")
            }
            Button(role: .destructive) {
                model.deleteDayPhoto(id: item.id)
            } label: {
                Label(OHText("削除", "刪除"), systemImage: "trash")
            }
        }
    }

    private func statPill(icon: String, text: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(tint)
            Text(text)
                .font(FoamFont.bold(12, relativeTo: .caption))
                .foregroundStyle(FoamTheme.ink)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.82), in: Capsule())
    }

    private func availableDayKeys(for plan: PairPlanEvent, media: [DayPhotoAttachment]) -> [String] {
        var set = Set(media.flatMap { $0.visibleDayKeys })
        if plan.spanDayCount <= 14 {
            set.formUnion(plan.dayKeys())
        }
        return set.sorted()
    }

    private func shortMonthDayTitle(_ dayKey: String) -> String {
        let parts = dayKey.split(separator: "-")
        guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else { return dayKey }
        return "\(m)/\(d)"
    }

    private func formattedDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
