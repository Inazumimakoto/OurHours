import OurHoursCore
import SwiftUI
import UIKit

enum CoupleHubSection: String, CaseIterable, Identifiable {
    case wishes
    case missions

    var id: String { rawValue }

    var title: String {
        switch self {
        case .wishes: OHText("やりたいこと", "願望清單")
        case .missions: OHText("ミッション", "任務")
        }
    }

    var symbolName: String {
        switch self {
        case .wishes: "star.fill"
        case .missions: "trophy.fill"
        }
    }
}

private enum WishFilterMode: String, CaseIterable, Identifiable {
    case all
    case upcoming
    case completed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: OHText("すべて", "全部")
        case .upcoming: OHText("これから", "待完成")
        case .completed: OHText("達成済み", "已完成")
        }
    }
}

private enum MissionStatusFilter: String, CaseIterable, Identifiable {
    case active
    case completed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .active: OHText("チャレンジ中", "挑戰中")
        case .completed: OHText("達成済み", "已完成")
        }
    }
}

struct CoupleHubView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    @Binding var isTabBarCollapsed: Bool
    @Binding var requestedSection: CoupleHubSection?
    @Binding var requestedMissionShowCompleted: Bool
    let onOpenDayDate: (Date) -> Void
    let onFocusMapCoordinate: (GeoCoordinate) -> Void
    let onOpenCustomizer: (BubbleCustomizationCategory) -> Void
    let onOpenHomeDecor: (HomeDecorSlotCategory) -> Void
    let onOpenMapConquest: () -> Void

    @State private var section: CoupleHubSection = .wishes
    @State private var wishFilter: WishFilterMode = .all
    @State private var missionStatusFilter: MissionStatusFilter = .active
    @State private var missionCategoryFilter: PairMissionCategory? = nil
    @State private var dismissedNotificationPrompt = false
    @State private var draftTitle = ""
    @State private var selectedCategory: PairWishCategory = .outing
    @State private var entryFocusRequest = 0
    @State private var showPresetsSheet = false
    @State private var selectedWishRoute: WishDetailRoute?
    @State private var pendingDayDateAfterSheet: Date?
    @State private var pendingMapCoordAfterSheet: GeoCoordinate?

    var body: some View {
        let wishes = model.allWishItems
        let completedWishes = wishes.filter(\.isCompleted)
        let missions = model.pairMissionProgressList()
        let completedMissionsCount = missions.count(where: \.isCompleted)

        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(OHText("ふたり", "兩人"))
                        .font(FoamFont.bold(22, relativeTo: .title2))
                        .foregroundStyle(FoamTheme.ink)

                    if section == .wishes {
                        Text(OHText("達成 \(completedWishes.count)/\(wishes.count)", "已完成 \(completedWishes.count)/\(wishes.count)"))
                            .font(FoamFont.bold(12, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.warmAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.84), in: Capsule())
                    } else {
                        Text(OHText("達成 \(completedMissionsCount)/\(missions.count)", "已完成 \(completedMissionsCount)/\(missions.count)"))
                            .font(FoamFont.bold(12, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.warmAccent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.84), in: Capsule())
                    }

                    Spacer(minLength: 4)

                    if section == .wishes {
                        Button {
                            showPresetsSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "lightbulb.fill")
                                    .font(.system(size: 11, weight: .bold))
                                Text(OHText("アイデア集", "靈感集"))
                                    .font(FoamFont.bold(12, relativeTo: .caption))
                            }
                            .foregroundStyle(FoamTheme.ink)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.88), in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(Color.white, lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.trailing, 58)

                sectionSwitcher
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)

            ScrollView {
                VStack(spacing: 14) {
                    if section == .wishes {
                        wishesContent(wishes: wishes)
                    } else {
                        missionsContent(missions: missions, completedCount: completedMissionsCount)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 110)
            }
            .refreshable {
                await model.refreshPairSyncFromUserPull()
            }
            .tabBarScrollCollapse(isCollapsed: $isTabBarCollapsed)
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            consumeRequestedRouteIfNeeded()
        }
        .onChange(of: requestedSection) { _, _ in
            consumeRequestedRouteIfNeeded()
        }
        .onChange(of: section) { _, _ in
            expandTabBar()
        }
        .onChange(of: wishFilter) { _, _ in
            expandTabBar()
        }
        .onChange(of: missionStatusFilter) { _, _ in
            expandTabBar()
        }
        .onChange(of: missionCategoryFilter) { _, _ in
            expandTabBar()
        }
        .task {
            await model.refreshMapRegionsIfNeeded()
        }
        .sheet(isPresented: $showPresetsSheet) {
            WishPresetPickerSheet()
        }
        .fullScreenCover(item: $selectedWishRoute, onDismiss: {
            if let date = pendingDayDateAfterSheet {
                pendingDayDateAfterSheet = nil
                onOpenDayDate(date)
            } else if let coord = pendingMapCoordAfterSheet {
                pendingMapCoordAfterSheet = nil
                onFocusMapCoordinate(coord)
            }
        }) { route in
            WishItemDetailSheet(
                wishID: route.id,
                onOpenDayDate: { targetDate in
                    pendingDayDateAfterSheet = targetDate
                },
                onFocusMapCoordinate: { coord in
                    pendingMapCoordAfterSheet = coord
                }
            )
        }
    }

    private var sectionSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(CoupleHubSection.allCases) { item in
                let active = section == item
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.78)) {
                        section = item
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.symbolName)
                            .font(.system(size: 12, weight: .bold))
                        Text(item.title)
                            .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                    }
                    .foregroundStyle(active ? FoamTheme.ink : FoamTheme.ink.opacity(0.62))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background {
                        if active {
                            SoapBubbleSurface(
                                cornerStyle: .capsule,
                                prominence: .vivid,
                                isTogether: model.isTogetherNow,
                                seed: item == .wishes ? 2.1 : 5.4,
                                wobbleScale: 0.4,
                                animated: false
                            )
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.white.opacity(0.56), in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 1)
        }
    }

    // MARK: - Wishes Segment

    @ViewBuilder
    private func wishesContent(wishes: [PairWishItem]) -> some View {
        quickWishComposer

        if !wishes.isEmpty {
            wishFilterRow(wishes: wishes)
        }

        let filtered = filteredWishes(from: wishes)
        if wishes.isEmpty {
            wishEmptyStateCard
        } else if filtered.isEmpty {
            VStack(spacing: 8) {
                Text(OHText("この条件の項目はありません", "沒有符合條件的項目"))
                    .font(FoamFont.bold(15, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink)
                Button(OHText("すべて表示", "顯示全部")) {
                    wishFilter = .all
                }
                .buttonStyle(FoamCardActionStyle(fullWidth: false))
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background {
                SoapBubbleSurface(
                    cornerStyle: .roundedRect(24),
                    prominence: .standard,
                    isTogether: model.isTogetherNow,
                    seed: 3.7,
                    wobbleScale: 0.3,
                    animated: false
                )
            }
        } else {
            VStack(spacing: 10) {
                ForEach(filtered) { item in
                    wishCard(item)
                }
            }
        }
    }

    private var quickWishComposer: some View {
        let canAdd = !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(PairWishCategory.allCases) { cat in
                        let selected = selectedCategory == cat
                        Button {
                            selectedCategory = cat
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: cat.symbolName)
                                    .font(.system(size: 10.5, weight: .bold))
                                Text(cat.displayName)
                                    .font(FoamFont.bold(11.5, relativeTo: .caption))
                            }
                            .foregroundStyle(selected ? .white : FoamTheme.ink.opacity(0.78))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(selected ? cat.accentColor : Color.white.opacity(0.84))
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

            HStack(spacing: 8) {
                PlanRapidEntryField(
                    text: $draftTitle,
                    placeholder: OHText("ふたりでやりたいことを追加…", "新增想一起做的事⋯"),
                    isEnabled: true,
                    autoFocusOnAppear: false,
                    focusRequest: entryFocusRequest,
                    onSubmit: submitNewWish
                )
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.92), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(FoamTheme.ink.opacity(0.10), lineWidth: 1)
                }

                Button {
                    submitNewWish()
                    entryFocusRequest &+= 1
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(
                            canAdd ? FoamTheme.ink : FoamTheme.ink.opacity(0.28),
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canAdd)
                .accessibilityLabel(OHText("やりたいことを追加", "新增願望"))
            }
        }
        .padding(14)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(24),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 2.9,
                wobbleScale: 0.25,
                animated: false,
                milkyFillOpacity: 0.88
            )
        }
        .shadow(color: FoamTheme.ink.opacity(0.08), radius: 8, y: 3)
    }

    private func submitNewWish() {
        let trimmed = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        _ = model.addWishItem(title: trimmed, category: selectedCategory)
        draftTitle = ""
    }

    private func wishFilterRow(wishes: [PairWishItem]) -> some View {
        let upcomingCount = wishes.count { !$0.isCompleted }
        let completedCount = wishes.count(where: \.isCompleted)

        return HStack(spacing: 6) {
            ForEach(WishFilterMode.allCases) { mode in
                let active = wishFilter == mode
                let count = switch mode {
                case .all: wishes.count
                case .upcoming: upcomingCount
                case .completed: completedCount
                }
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                        wishFilter = mode
                    }
                } label: {
                    Text("\(mode.title) (\(count))")
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(active ? .white : FoamTheme.ink.opacity(0.76))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(active ? FoamTheme.ink : Color.white.opacity(0.84))
                                .overlay {
                                    if !active {
                                        Capsule().strokeBorder(Color.white, lineWidth: 1)
                                    }
                                }
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private func filteredWishes(from wishes: [PairWishItem]) -> [PairWishItem] {
        switch wishFilter {
        case .all: wishes
        case .upcoming: wishes.filter { !$0.isCompleted }
        case .completed: wishes.filter(\.isCompleted)
        }
    }

    private func wishCard(_ item: PairWishItem) -> some View {
        let linkedAttachments = item.linkedPhotoIDs.compactMap { model.mediaAttachment(id: $0) }
        let firstPhoto = linkedAttachments.first

        return HStack(spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.76)) {
                    model.toggleWishCompletion(id: item.id)
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(item.isCompleted ? item.category.accentColor : Color.white.opacity(0.92))
                        .frame(width: 28, height: 28)
                        .overlay {
                            Circle().strokeBorder(
                                item.isCompleted ? Color.clear : FoamTheme.ink.opacity(0.28),
                                lineWidth: 1.8
                            )
                        }
                    if item.isCompleted {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isCompleted ? OHText("\(item.title)を未達成に戻す", "將「\(item.title)」標示為未完成") : OHText("\(item.title)を達成にする", "將「\(item.title)」標示為已完成"))

            Button {
                selectedWishRoute = WishDetailRoute(id: item.id)
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title)
                            .font(FoamFont.bold(15.5, relativeTo: .body))
                            .foregroundStyle(FoamTheme.ink.opacity(item.isCompleted ? 0.88 : 0.96))
                            .multilineTextAlignment(.leading)

                        HStack(spacing: 6) {
                            HStack(spacing: 3) {
                                Image(systemName: item.category.symbolName)
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(item.category.displayName)
                                    .font(FoamFont.bold(10.5, relativeTo: .caption2))
                            }
                            .foregroundStyle(item.category.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(item.category.accentColor.opacity(0.12), in: Capsule())

                            if item.isCompleted, let dayKey = item.completedDayKey {
                                Text(OHText("\(formattedSlashDate(dayKey)) 達成", "於 \(formattedSlashDate(dayKey)) 完成"))
                                    .font(FoamFont.bold(10.5, relativeTo: .caption2))
                                    .foregroundStyle(Color(red: 0.14, green: 0.45, blue: 0.34))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color(red: 0.85, green: 0.96, blue: 0.90), in: Capsule())
                            }
                        }

                        if let note = item.note, !note.isEmpty {
                            Text(note)
                                .font(FoamFont.regular(12, relativeTo: .caption))
                                .foregroundStyle(FoamTheme.ink.opacity(0.68))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    if let firstPhoto {
                        ZStack(alignment: .bottomTrailing) {
                            Group {
                                if let image = model.dayMediaThumbnail(for: firstPhoto) ?? model.dayPhotoImage(id: firstPhoto.id) {
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                } else {
                                    FoamTheme.cream.opacity(0.8)
                                        .overlay {
                                            Image(systemName: firstPhoto.mediaKind == .video ? "video.fill" : "photo")
                                                .font(.system(size: 14, weight: .bold))
                                                .foregroundStyle(FoamTheme.ink.opacity(0.55))
                                        }
                                }
                            }
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.white, lineWidth: 1.2)
                            }

                            if linkedAttachments.count > 1 {
                                Text("+\(linkedAttachments.count - 1)")
                                    .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Color.black.opacity(0.64), in: Capsule())
                                    .padding(3)
                            }
                        }
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(FoamTheme.ink.opacity(0.32))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 4)
        .padding(.trailing, 14)
        .padding(.vertical, 10)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(22),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: Double(abs(item.id.hashValue % 40)) * 0.23,
                wobbleScale: 0.25,
                animated: false,
                milkyFillOpacity: item.isCompleted ? 0.90 : 0.82
            )
        }
        .shadow(color: FoamTheme.ink.opacity(0.06), radius: 6, y: 2)
        .contextMenu {
            Button {
                selectedWishRoute = WishDetailRoute(id: item.id)
            } label: {
                Label(OHText("写真・日付を編集", "編輯照片與日期"), systemImage: "photo.on.rectangle")
            }
            Button {
                model.toggleWishCompletion(id: item.id)
            } label: {
                Label(item.isCompleted ? OHText("未達成に戻す", "標示為未完成") : OHText("達成にする", "標示為已完成"), systemImage: item.isCompleted ? "arrow.uturn.backward" : "checkmark")
            }
            Button(role: .destructive) {
                model.deleteWishItem(id: item.id)
            } label: {
                Label(OHText("削除", "刪除"), systemImage: "trash")
            }
        }
    }

    private var wishEmptyStateCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "star.bubble.fill")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(FoamTheme.warmAccent)
            Text(OHText("ふたりのやりたいことリスト", "兩人的願望清單"))
                .font(FoamFont.bold(17, relativeTo: .headline))
                .foregroundStyle(FoamTheme.ink)
            Text(OHText("行きたいお店や叶えたい約束を追加しておくと、チェックした日にアルバムの写真やカレンダーと紐付けて思い出カードに残せます。", "把想去的店、想一起實現的約定寫下來。勾選完成後，就能連結當天的照片和行事曆，留下一張回憶卡。"))
                .font(FoamFont.regular(13, relativeTo: .footnote))
                .foregroundStyle(FoamTheme.ink.opacity(0.72))
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            Button(OHText("アイデア集から選ぶ", "從靈感集挑選")) {
                showPresetsSheet = true
            }
            .buttonStyle(FoamCardActionStyle(fullWidth: false))
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(24),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 4.5,
                wobbleScale: 0.3,
                animated: false,
                milkyFillOpacity: 0.88
            )
        }
        .shadow(color: FoamTheme.ink.opacity(0.08), radius: 8, y: 3)
    }

    // MARK: - Missions Segment

    @ViewBuilder
    private func missionsContent(missions: [PairMissionProgress], completedCount: Int) -> some View {
        let conquest = model.mapConquestSummary
        let decorProgress = model.homeDecorUnlockProgress()
        let activeMissions = missions.filter { !$0.isCompleted }
        let completedMissions = missions.filter(\.isCompleted)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(OHText("自動達成ミッション", "自動完成的任務"))
                        .font(FoamFont.bold(16, relativeTo: .headline))
                        .foregroundStyle(FoamTheme.ink)
                    Text(OHText("達成すると限定しゃぼん玉パーツやホーム飾りが解放されます", "完成任務就能解鎖限定泡泡配件和首頁裝飾"))
                        .font(FoamFont.regular(12, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.68))
                }
                Spacer(minLength: 4)
                Text("\(completedCount) / \(missions.count)")
                    .font(FoamFont.bold(17, relativeTo: .headline))
                    .foregroundStyle(FoamTheme.warmAccent)
            }

            ProgressView(value: Double(completedCount), total: Double(max(1, missions.count)))
                .tint(FoamTheme.warmAccent)

            HStack(spacing: 6) {
                if let rank = decorProgress.currentMilestoneRank {
                    HStack(spacing: 4) {
                        Image(systemName: rank.symbolName)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Color(red: 0.86, green: 0.56, blue: 0.14))
                        Text(OHText("ランク: \(rank.title)", "等級：\(rank.title)"))
                            .font(FoamFont.bold(11.5, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.90), in: Capsule())
                }
                if let nextRank = decorProgress.nextMilestoneRank {
                    let rem = max(1, nextRank.requiredCount - completedCount)
                    Text(OHText("「\(nextRank.title)」まであと\(rem)個", "再完成 \(rem) 個任務就能升到「\(nextRank.title)」"))
                        .font(FoamFont.medium(11, relativeTo: .caption2))
                        .foregroundStyle(FoamTheme.ink.opacity(0.72))
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        onOpenCustomizer(.color)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .bold))
                            Text(OHText("しゃぼん玉着せ替え", "泡泡換裝"))
                                .font(FoamFont.bold(11.5, relativeTo: .caption))
                        }
                        .foregroundStyle(FoamTheme.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.86), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        onOpenHomeDecor(.aura)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 11, weight: .bold))
                            Text(OHText("ホーム飾り", "首頁裝飾"))
                                .font(FoamFont.bold(11.5, relativeTo: .caption))
                            if !model.unseenUnlockedHomeDecorIDs.isEmpty {
                                Circle()
                                    .fill(FoamTheme.warmAccent)
                                    .frame(width: 6, height: 6)
                            }
                        }
                        .foregroundStyle(FoamTheme.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.86), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Button {
                        onOpenMapConquest()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "globe.asia.australia.fill")
                                .font(.system(size: 11, weight: .bold))
                            Text(OHText("日本 \(conquest.visitedPrefectureCount)/47 · 世界 \(conquest.visitedCountryCount)国", "日本 \(conquest.visitedPrefectureCount)/47 · 全球 \(conquest.visitedCountryCount) 國"))
                                .font(FoamFont.bold(11.5, relativeTo: .caption))
                        }
                        .foregroundStyle(FoamTheme.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.86), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(24),
                prominence: .vivid,
                isTogether: model.isTogetherNow,
                seed: 6.1,
                wobbleScale: 0.3,
                animated: false
            )
        }
        .shadow(color: FoamTheme.ink.opacity(0.08), radius: 8, y: 3)

        if !dismissedNotificationPrompt && model.notificationAuthorizationStatus == .notDetermined {
            HStack(spacing: 10) {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(FoamTheme.warmAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(OHText("達成したら通知でお知らせ", "完成任務時通知我"))
                        .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                    Text(OHText("バックグラウンドでの達成もプッシュ通知で届きます", "即使在背景完成任務，也會收到推播通知"))
                        .font(FoamFont.regular(11.5, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.66))
                }
                Spacer(minLength: 4)
                Button(OHText("オンにする", "開啟")) {
                    model.requestNotificationPermission()
                }
                .font(FoamFont.bold(12, relativeTo: .caption))
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(FoamTheme.ink, in: Capsule())
                .buttonStyle(.plain)

                Button {
                    dismissedNotificationPrompt = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(FoamTheme.ink.opacity(0.45))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(OHText("閉じる", "關閉"))
            }
            .padding(12)
            .background {
                SoapBubbleSurface(
                    cornerStyle: .roundedRect(20),
                    prominence: .standard,
                    isTogether: model.isTogetherNow,
                    seed: 7.2,
                    wobbleScale: 0.25,
                    animated: false,
                    milkyFillOpacity: 0.90
                )
            }
        }

        HStack(spacing: 6) {
            ForEach(MissionStatusFilter.allCases) { status in
                let active = missionStatusFilter == status
                let count = status == .active ? activeMissions.count : completedMissions.count
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                        missionStatusFilter = status
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: status == .active ? "flame.fill" : "checkmark.seal.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("\(status.title) (\(count))")
                            .font(FoamFont.bold(12.5, relativeTo: .caption))
                    }
                    .foregroundStyle(active ? .white : FoamTheme.ink.opacity(0.78))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(active ? FoamTheme.ink : Color.white.opacity(0.84))
                            .overlay {
                                if !active {
                                    Capsule().strokeBorder(Color.white, lineWidth: 1)
                                }
                            }
                    )
                }
                .buttonStyle(.plain)
            }
        }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                missionFilterChip(title: OHText("すべて", "全部"), category: nil)
                ForEach(PairMissionCategory.allCases) { category in
                    missionFilterChip(title: category.displayName, category: category)
                }
            }
        }

        let basePool = missionStatusFilter == .active
            ? activeMissions.sorted { $0.fraction > $1.fraction }
            : completedMissions
        let visible = basePool.filter {
            missionCategoryFilter == nil || $0.definition.category == missionCategoryFilter
        }

        if visible.isEmpty {
            VStack(spacing: 10) {
                if missionCategoryFilter != nil {
                    Text(OHText("このカテゴリの\(missionStatusFilter.title)ミッションはありません", "這個類別沒有「\(missionStatusFilter.title)」的任務"))
                        .font(FoamFont.bold(14.5, relativeTo: .subheadline))
                        .foregroundStyle(FoamTheme.ink)
                    Button(OHText("カテゴリをすべて表示", "顯示所有類別")) {
                        missionCategoryFilter = nil
                    }
                    .buttonStyle(FoamCardActionStyle(fullWidth: false))
                } else if missionStatusFilter == .active {
                    Image(systemName: "party.popper.fill")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(FoamTheme.warmAccent)
                    Text(OHText("すべてのミッションを達成しました！", "所有任務都完成了！"))
                        .font(FoamFont.bold(15.5, relativeTo: .headline))
                        .foregroundStyle(FoamTheme.ink)
                    Button(OHText("達成済みを見る", "查看已完成的任務")) {
                        missionStatusFilter = .completed
                    }
                    .buttonStyle(FoamCardActionStyle(fullWidth: false))
                } else {
                    Text(OHText("まだ達成したミッションはありません", "還沒有完成任何任務"))
                        .font(FoamFont.bold(15, relativeTo: .subheadline))
                        .foregroundStyle(FoamTheme.ink)
                    Button(OHText("チャレンジ中を見る", "查看挑戰中的任務")) {
                        missionStatusFilter = .active
                    }
                    .buttonStyle(FoamCardActionStyle(fullWidth: false))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity)
            .background {
                SoapBubbleSurface(
                    cornerStyle: .roundedRect(22),
                    prominence: .standard,
                    isTogether: model.isTogetherNow,
                    seed: 4.8,
                    wobbleScale: 0.25,
                    animated: false,
                    milkyFillOpacity: 0.88
                )
            }
        } else {
            VStack(spacing: 10) {
                ForEach(visible) { item in
                    missionCard(item)
                }
            }
        }
    }

    private func consumeRequestedRouteIfNeeded() {
        guard let requestedSection else { return }
        section = requestedSection
        if requestedSection == .missions {
            missionStatusFilter = requestedMissionShowCompleted ? .completed : .active
        }
        self.requestedSection = nil
        requestedMissionShowCompleted = false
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

    private func missionFilterChip(title: String, category: PairMissionCategory?) -> some View {
        let active = missionCategoryFilter == category
        return Button {
            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                missionCategoryFilter = category
            }
        } label: {
            Text(title)
                .font(FoamFont.bold(12, relativeTo: .caption))
                .foregroundStyle(active ? .white : FoamTheme.ink.opacity(0.76))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(active ? FoamTheme.ink : Color.white.opacity(0.84))
                        .overlay {
                            if !active {
                                Capsule().strokeBorder(Color.white, lineWidth: 1)
                            }
                        }
                )
        }
        .buttonStyle(.plain)
    }

    private func missionCard(_ progress: PairMissionProgress) -> some View {
        let def = progress.definition
        let rewards = MissionRewardCatalog.rewards(forMissionID: def.id)
        let tint: Color = progress.isCompleted
            ? Color(red: 0.14, green: 0.56, blue: 0.39)
            : def.category.accentColor

        return HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(tint.opacity(progress.isCompleted ? 0.18 : 0.12))
                    .frame(width: 44, height: 44)
                Image(systemName: def.symbolName)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(tint)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(def.title)
                        .font(FoamFont.bold(15, relativeTo: .subheadline))
                        .foregroundStyle(FoamTheme.ink)
                    Spacer(minLength: 4)
                    if progress.isCompleted {
                        Text(OHText("達成！", "達成了！"))
                            .font(FoamFont.bold(11, relativeTo: .caption2))
                            .foregroundStyle(Color(red: 0.14, green: 0.45, blue: 0.34))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(red: 0.85, green: 0.96, blue: 0.90), in: Capsule())
                    } else {
                        Text(progress.progressText)
                            .font(.system(size: 11.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(FoamTheme.ink.opacity(0.68))
                    }
                }

                Text(def.subtitle)
                    .font(FoamFont.regular(12, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink.opacity(0.66))

                ProgressView(value: progress.fraction, total: 1.0)
                    .tint(tint)

                if !rewards.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(rewards) { reward in
                                missionRewardChip(reward, unlocked: progress.isCompleted)
                            }
                        }
                        .padding(.top, 2)
                    }
                }
            }
        }
        .padding(14)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(22),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: Double(abs(def.id.hashValue % 37)) * 0.19,
                wobbleScale: 0.25,
                animated: false,
                milkyFillOpacity: progress.isCompleted ? 0.92 : 0.82
            )
        }
        .shadow(color: FoamTheme.ink.opacity(0.06), radius: 6, y: 2)
    }

    @ViewBuilder
    private func missionRewardChip(_ reward: MissionRewardDescriptor, unlocked: Bool) -> some View {
        let chipLabel = HStack(spacing: 4) {
            Image(systemName: unlocked ? "gift.fill" : reward.symbolName)
                .font(.system(size: 10, weight: .bold))
            Text(reward.title)
                .font(FoamFont.bold(10.5, relativeTo: .caption2))
        }
        .foregroundStyle(unlocked ? FoamTheme.ink : FoamTheme.ink.opacity(0.66))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(unlocked ? Color(red: 1.0, green: 0.95, blue: 0.84) : Color.white.opacity(0.70))
                .overlay {
                    Capsule().strokeBorder(
                        unlocked ? FoamTheme.warmAccent.opacity(0.45) : FoamTheme.ink.opacity(0.08),
                        lineWidth: 1
                    )
                }
        )

        if unlocked {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                switch reward.kind {
                case let .bubblePart(category):
                    onOpenCustomizer(category)
                case let .homeDecor(slot):
                    onOpenHomeDecor(slot)
                case .titleBadge:
                    onOpenHomeDecor(.titleBadge)
                }
            } label: {
                chipLabel
            }
            .buttonStyle(.plain)
        } else {
            chipLabel
        }
    }

    private func formattedSlashDate(_ dayKey: String) -> String {
        dayKey.replacingOccurrences(of: "-", with: "/")
    }
}

private struct WishPresetPickerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let existingTitles = Set(model.allWishItems.map { $0.title.trimmingCharacters(in: .whitespacesAndNewlines) })

        NavigationStack {
            ZStack {
                FoamTheme.sky(together: model.isTogetherNow).ignoresSafeArea()
                FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true).ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(PairWishCategory.allCases) { category in
                            let presets = PairWishPresetCatalog.presets.filter { $0.category == category }
                            if !presets.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 6) {
                                        Image(systemName: category.symbolName)
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(category.accentColor)
                                        Text(category.displayName)
                                            .font(FoamFont.bold(15, relativeTo: .subheadline))
                                            .foregroundStyle(FoamTheme.ink)
                                    }

                                    ForEach(presets) { preset in
                                        let added = preset.matchesTitle(in: existingTitles)
                                        HStack(spacing: 10) {
                                            Text(preset.title)
                                                .font(FoamFont.medium(14.5, relativeTo: .body))
                                                .foregroundStyle(FoamTheme.ink)
                                                .frame(maxWidth: .infinity, alignment: .leading)

                                            Button {
                                                guard !added else { return }
                                                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                                                _ = model.addWishItem(title: preset.title, category: preset.category)
                                            } label: {
                                                Text(added ? OHText("追加済み", "已加入") : OHText("追加", "新增"))
                                                    .font(FoamFont.bold(12, relativeTo: .caption))
                                                    .foregroundStyle(added ? FoamTheme.ink.opacity(0.45) : .white)
                                                    .padding(.horizontal, 11)
                                                    .padding(.vertical, 5)
                                                    .background(
                                                        added ? FoamTheme.ink.opacity(0.10) : category.accentColor,
                                                        in: Capsule()
                                                    )
                                            }
                                            .buttonStyle(.plain)
                                            .disabled(added)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 9)
                                        .background(Color.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    }
                                }
                                .padding(14)
                                .background {
                                    SoapBubbleSurface(
                                        cornerStyle: .roundedRect(22),
                                        prominence: .standard,
                                        isTogether: model.isTogetherNow,
                                        seed: 3.3,
                                        wobbleScale: 0.25,
                                        animated: false,
                                        milkyFillOpacity: 0.86
                                    )
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle(OHText("アイデア集", "靈感集"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(OHText("閉じる", "關閉")) { dismiss() }
                        .fontWeight(.bold)
                }
            }
        }
        .preferredColorScheme(.light)
        .font(FoamFont.medium(16))
        .foregroundStyle(FoamTheme.ink)
    }
}

extension PairWishCategory {
    var accentColor: Color {
        switch self {
        case .outing: Color(red: 0.94, green: 0.45, blue: 0.34)
        case .gourmet: Color(red: 0.92, green: 0.56, blue: 0.18)
        case .travel: Color(red: 0.24, green: 0.58, blue: 0.90)
        case .home: Color(red: 0.30, green: 0.66, blue: 0.52)
        case .seasonal: Color(red: 0.86, green: 0.42, blue: 0.66)
        case .dream: Color(red: 0.52, green: 0.44, blue: 0.88)
        }
    }
}

extension PairMissionCategory {
    var accentColor: Color {
        switch self {
        case .time: Color(red: 0.94, green: 0.48, blue: 0.36)
        case .memories: Color(red: 0.86, green: 0.44, blue: 0.68)
        case .travel: Color(red: 0.24, green: 0.58, blue: 0.90)
        case .wishes: Color(red: 0.56, green: 0.44, blue: 0.88)
        }
    }
}
