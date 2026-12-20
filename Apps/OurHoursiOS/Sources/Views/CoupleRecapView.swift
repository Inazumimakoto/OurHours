import AVFoundation
import CoreHaptics
import OurHoursCore
import SwiftUI
import UIKit

struct CoupleRecapView: View {
    @Environment(AppModel.self) private var model
    @State private var selectedPeriod: CoupleRecapPeriod
    @State private var referenceDate = Date.now

    @State private var prepared: RecapHistory?
    @State private var page: RecapPage?

    init(initialPeriod: CoupleRecapPeriod) {
        _selectedPeriod = State(initialValue: initialPeriod)
    }

    var body: some View {
        let request = RecapRequest(data: model.recapDataKey, period: selectedPeriod, regions: model.mapRegionResolver.cache)
        Group {
            if let page, let prepared, prepared.key.pairID == request.data.pairID {
                RecapScreen(
                    selectedPeriod: Binding(get: { page.report.period }, set: { selectedPeriod = $0 }),
                    periods: page.periods, report: page.report, periodPins: page.pins,
                    featuredIDs: page.featuredIDs
                )
                .environment(\.recapThumbnailIDs, prepared.thumbnailIDs)
            } else {
                RecapPastelSky(slide: .intro).ignoresSafeArea()
            }
        }
        .task(id: request) {
            let history: RecapHistory
            if let prepared, prepared.key == request.data {
                history = prepared
            } else {
                history = await RecapHistory.prepare(key: request.data, memos: model.recapMemos, now: referenceDate)
            }
            guard !Task.isCancelled else { return }
            let next = await history.page(for: request, now: referenceDate)
            guard !Task.isCancelled else { return }
            prepared = history
            page = next
        }
    }
}

private struct RecapRequest: Equatable, Sendable {
    let data: RecapDataKey
    let period: CoupleRecapPeriod
    let regions: [String: ResolvedPinRegion]
}

private struct RecapPage: Sendable {
    let report: CoupleRecapReport
    let periods: [CoupleRecapPeriod]
    let pins: [MemoryMapPin]
    let featuredIDs: Set<UUID>
}

private struct RecapHistory: Sendable {
    let key: RecapDataKey
    let inputs: RecapReportInputs
    let periods: [CoupleRecapPeriod]
    let pins: [MemoryMapPin]
    let thumbnailIDs: [UUID: UUID]

    @concurrent static func prepare(key: RecapDataKey, memos: [String: String], now: Date) async -> Self {
        let inputs = key.inputs(memos: memos)
        var thumbnailIDs = [UUID: UUID]()
        for items in inputs.media.values {
            for item in items.reversed() { thumbnailIDs[item.id] = item.thumbnailAssetID }
        }
        return Self(
            key: key, inputs: inputs, periods: inputs.periods(asOf: now),
            pins: MemoryMapPinBuilder.buildPins(from: key.journal, pairID: key.pairID), thumbnailIDs: thumbnailIDs
        )
    }

    @concurrent func page(for request: RecapRequest, now: Date) async -> RecapPage {
        let period = request.period
        let report = inputs.report(for: period, regions: request.regions, now: now)
        return RecapPage(
            report: report, periods: periods.contains(period) ? periods : [period] + periods,
            pins: pins.filter { period.contains(dayKey: $0.dayKey) }, featuredIDs: Set(report.featuredPhotoIDs)
        )
    }
}

private extension EnvironmentValues {
    @Entry var recapThumbnailIDs: [UUID: UUID] = [:]
}

private enum RecapSlideKind: Hashable, Identifiable {
    case intro
    case totalTimeReveal
    case calendarOrYear
    case weekdayRhythm
    case timeOfDayRhythm
    case longestDay
    case places
    case memories
    case bestShot
    case finale

    var id: Self { self }

    func duration(for report: CoupleRecapReport) -> TimeInterval {
        switch self {
        case .intro:
            return 3.2
        case .totalTimeReveal:
            return 3.7
        case .calendarOrYear:
            switch report.period {
            case .month:
                let met = max(1, report.metDays)
                let step = min(0.18, max(0.085, 2.1 / Double(met)))
                let waveEnd = 0.28 + Double(met - 1) * step + 0.48
                return min(4.4, max(2.8, waveEnd + 1.15))
            case .year:
                return 4.0
            }
        case .weekdayRhythm:
            return 3.8
        case .timeOfDayRhythm:
            return 3.6
        case .longestDay:
            return 3.2
        case .places:
            return 4.4
        case .memories:
            let lastDelay: TimeInterval = !report.planTitles.isEmpty
                ? 1.42
                : (!report.completedWishTitles.isEmpty ? 1.18 : 0.90)
            return lastDelay + 0.60 + 1.35
        case .bestShot:
            return 4.0
        case .finale:
            return 2.6
        }
    }
}

private struct RecapScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Binding var selectedPeriod: CoupleRecapPeriod
    let periods: [CoupleRecapPeriod]
    let report: CoupleRecapReport
    let periodPins: [MemoryMapPin]
    let featuredIDs: Set<UUID>

    @AppStorage("ourhours.recap.bestShotIDs.v1") private var bestShotStorage = "{}"
    @State private var slide = 0
    @State private var replayEpoch = 0
    @State private var slideRestartEpoch = 0
    @State private var showsDashboard = false
    @State private var bestShotMap: [String: String] = [:]
    @Environment(\.recapThumbnailIDs) private var thumbnailIDs
    @State private var posters: [RecapPoster] = []
    @State private var progressTracker = RecapProgressTracker()
    @State private var isBubblePopPending = false
    @GestureState private var isPressHolding = false
    @State private var isMapInteracting = false
    @State private var isBestShotInteracted = false
    @State private var mapFocusCoordinate: GeoCoordinate?

    private static let ink = FoamTheme.ink
    private static let skyAccent = Color(red: 0.28, green: 0.58, blue: 0.94)
    private static let coralAccent = Color(red: 0.94, green: 0.44, blue: 0.56)
    private static let mintAccent = Color(red: 0.18, green: 0.70, blue: 0.56)
    private static let goldAccent = Color(red: 0.88, green: 0.58, blue: 0.16)
    private static let lavenderAccent = Color(red: 0.56, green: 0.44, blue: 0.92)

    private var partnerName: String? {
        let trimmed = model.partnerNickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var togetherTimeHeading: String {
        partnerName.map { OHText("\($0)と過ごした時間", "和\($0)共度的時光") } ?? OHText("ふたりで過ごした時間", "兩人的相處時間")
    }

    private var slides: [RecapSlideKind] {
        var result: [RecapSlideKind] = [.intro, .totalTimeReveal, .calendarOrYear, .weekdayRhythm, .timeOfDayRhythm]
        if report.longestDay != nil { result.append(.longestDay) }
        if !periodPins.isEmpty || !report.allPlaces.isEmpty { result.append(.places) }
        result.append(.memories)
        if !report.featuredPhotoIDs.isEmpty { result.append(.bestShot) }
        result.append(.finale)
        return result
    }

    private var activeBestShotID: UUID? {
        if let saved = bestShotMap[report.period.id],
           let uuid = UUID(uuidString: saved),
           featuredIDs.contains(uuid) {
            return uuid
        }
        return report.longestDay?.heroPhotoID ?? report.featuredPhotoIDs.first
    }

    private var posterKey: RecapPosterKey? {
        guard report.hasAnyData else { return nil }
        let id = activeBestShotID
        return RecapPosterKey(
            period: report.period, totalSeconds: report.totalSeconds, metDays: report.metDays,
            photoCount: report.photoCount, topPlace: report.topPlaces.first?.title,
            heading: togetherTimeHeading,
            photo: id.map { RecapPhotoRequest(id: $0, thumbnailID: thumbnailIDs[$0], revision: model.assetRevision, size: .poster) }
        )
    }

    private var currentPoster: RecapPoster? {
        let key = posterKey
        return posters.first { $0.key == key }
    }

    private var shareImage: Image? { currentPoster?.shareImage }

    private func selectBestShot(_ id: UUID) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        var next = bestShotMap
        next[report.period.id] = id.uuidString
        if let encoded = try? JSONEncoder().encode(next),
           let string = String(data: encoded, encoding: .utf8) {
            bestShotMap = next
            bestShotStorage = string
        }
        isBestShotInteracted = true
    }

    private var isPlaybackPaused: Bool {
        showsDashboard || scenePhase != .active || isPressHolding || isMapInteracting || isBestShotInteracted || isBubblePopPending
    }

    var body: some View {
        let currentSlides = slides
        let clampedIndex = min(max(0, slide), max(0, currentSlides.count - 1))
        let activeSlide = currentSlides[clampedIndex]

        VStack(spacing: 8) {
            headerBar
                .padding(.horizontal, 18)
                .padding(.top, 8)

            if !report.hasAnyData {
                Spacer()
                ContentUnavailableView {
                    Label(OHText("この期間の記録はまだありません", "這段期間還沒有紀錄"), systemImage: "sun.max")
                        .foregroundStyle(Self.ink)
                } description: {
                    Text(
                        partnerName.map { OHText("\($0)と過ごした時間や写真が増えると、ここにレポートが届きます。", "等你和\($0)累積更多相處時間或照片，就能在這裡看到回顧。") }
                            ?? OHText("ふたりで過ごした時間や写真が増えると、ここにレポートが届きます。", "等兩人累積更多相處時間或照片，就能在這裡看到回顧。")
                    )
                    .foregroundStyle(Self.ink.opacity(0.68))
                } actions: {
                    periodMenu
                }
                Spacer()
            } else if showsDashboard {
                dashboardBody
                    .transition(.opacity)
            } else {
                storyDeck(activeSlide: activeSlide, slideIndex: clampedIndex, slides: currentSlides)
                    .transition(.opacity)
            }
        }
        .background {
            RecapPastelSky(slide: showsDashboard ? .intro : activeSlide)
                .ignoresSafeArea()
        }
        .foregroundStyle(Self.ink)
        .tint(Self.coralAccent)
        .preferredColorScheme(.light)
        .onChange(of: selectedPeriod) {
            slide = 0
            replayEpoch += 1
            slideRestartEpoch = 0
            showsDashboard = false
            isBubblePopPending = false
            isMapInteracting = false
            isBestShotInteracted = false
        }
        .onChange(of: slide) {
            let currentSlides = slides
            let idx = min(max(0, slide), max(0, currentSlides.count - 1))
            isBubblePopPending = currentSlides[idx] == .totalTimeReveal
            isMapInteracting = false
            isBestShotInteracted = false
        }
        .onChange(of: bestShotStorage, initial: true) { _, value in
            bestShotMap = (try? JSONDecoder().decode([String: String].self, from: Data(value.utf8))) ?? [:]
        }
        .task(id: posterKey) { [key = posterKey] in
            guard let key, !posters.contains(where: { $0.key == key }) else { return }
            // Keep ImageRenderer out of the sheet presentation animation.
            try? await Task.sleep(for: .milliseconds(posters.isEmpty ? 450 : 90))
            guard !Task.isCancelled else { return }
            var background: UIImage?
            if let photo = key.photo { background = await photo.load(from: model) }
            guard !Task.isCancelled else { return }
            renderPoster(key: key, background: background)
        }
    }

    // MARK: - Top Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            if showsDashboard {
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                        showsDashboard = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 13, weight: .bold))
                        Text(OHText("ストーリー", "故事"))
                            .font(FoamFont.bold(14, relativeTo: .subheadline))
                    }
                    .foregroundStyle(Self.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 40)
                    .background(Color.white.opacity(0.86), in: Capsule())
                    .overlay { Capsule().strokeBorder(Color.white, lineWidth: 1) }
                    .shadow(color: Self.ink.opacity(0.08), radius: 5, y: 2)
                }
                .buttonStyle(.plain)
            }

            periodMenu

            Spacer()

            if report.hasAnyData, let shareImage {
                ShareLink(item: shareImage, preview: SharePreview(report.period.subtitle, image: shareImage)) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Self.ink)
                        .frame(width: 40, height: 40)
                        .background(Color.white.opacity(0.86), in: Circle())
                        .overlay { Circle().strokeBorder(Color.white, lineWidth: 1) }
                        .shadow(color: Self.ink.opacity(0.08), radius: 5, y: 2)
                }
                .accessibilityLabel(OHText("レポートを共有", "分享回顧"))
            }

            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Self.ink)
                    .frame(width: 40, height: 40)
                    .background(Color.white.opacity(0.86), in: Circle())
                    .overlay { Circle().strokeBorder(Color.white, lineWidth: 1) }
                    .shadow(color: Self.ink.opacity(0.08), radius: 5, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(OHText("閉じる", "關閉"))
        }
        .frame(minHeight: 44)
    }

    private var periodMenu: some View {
        Menu {
            Picker("期間", selection: $selectedPeriod) {
                ForEach(periods) { Text($0.title).tag($0) }
            }
        } label: {
            HStack(spacing: 5) {
                Text(selectedPeriod.title)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
            }
            .font(FoamFont.bold(15, relativeTo: .headline))
            .foregroundStyle(Self.ink)
            .padding(.horizontal, 14)
            .frame(height: 40)
            .background(Color.white.opacity(0.86), in: Capsule())
            .overlay { Capsule().strokeBorder(Color.white, lineWidth: 1) }
            .shadow(color: Self.ink.opacity(0.08), radius: 5, y: 2)
        }
        .accessibilityLabel(OHText("期間を選択、\(selectedPeriod.title)", "選擇期間，\(selectedPeriod.title)"))
    }

    // MARK: - Story Mode (Instagram-Style Auto-Playing Progress Bar + Left Restart/Back + Right Next)

    private func storyDeck(activeSlide: RecapSlideKind, slideIndex: Int, slides: [RecapSlideKind]) -> some View {
        let count = slides.count
        let isLastSlide = slideIndex >= count - 1
        return VStack(spacing: 8) {
            RecapStoryProgressBar(
                count: count,
                currentIndex: slideIndex,
                duration: activeSlide.duration(for: report),
                isPaused: isPlaybackPaused,
                isLastSlide: isLastSlide,
                replayToken: "\(selectedPeriod.id)-\(replayEpoch)-\(slideRestartEpoch)",
                reduceMotion: reduceMotion,
                tracker: progressTracker,
                onAutoAdvance: {
                    handleRightTap()
                }
            )
            .padding(.horizontal, 18)

            ZStack {
                slidePage(kind: activeSlide)
                    .id("\(selectedPeriod.id)-\(slideIndex)-\(replayEpoch)-\(slideRestartEpoch)")
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: slideIndex)

            Text(slideIndex == count - 1 ? OHText("左タップで最初から・もどる", "點左側重播或返回") : OHText("左タップで最初から・もどる · 右タップでつぎへ", "點左側重播或返回，點右側繼續"))
                .font(FoamFont.medium(11, relativeTo: .caption2))
                .foregroundStyle(Self.ink.opacity(0.48))
                .padding(.bottom, 6)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func slidePage(kind: RecapSlideKind) -> some View {
        switch kind {
        case .intro:
            storyTapOverlayPage {
                introSlide
            }
        case .totalTimeReveal:
            storyBubbleRevealPage {
                bubblePopRevealSlide
            }
        case .calendarOrYear:
            storyTapOverlayPage {
                calendarOrYearSlide
            }
        case .weekdayRhythm:
            storyTapOverlayPage {
                weekdaySlide
            }
        case .timeOfDayRhythm:
            storyTapOverlayPage {
                timeOfDaySlide
            }
        case .longestDay:
            storyTapOverlayPage {
                longestDaySlide
            }
        case .places:
            placesInteractiveSlidePage
        case .memories:
            storyTapOverlayPage {
                memoriesSlide
            }
        case .bestShot:
            storyEdgeRailPage {
                bestShotSlide
            }
        case .finale:
            storyInteractiveActionPage {
                finalePosterSection
            } actions: {
                finaleActionsSection
            }
        }
    }

    /// Full-area left 32% / right 68% invisible tap zones + press-and-hold pause over non-interactive slides.
    private func storyTapOverlayPage<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    content()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)

            GeometryReader { geo in
                HStack(spacing: 0) {
                    Color.clear
                        .frame(width: geo.size.width * 0.32)
                        .contentShape(Rectangle())
                        .onTapGesture { handleLeftTap() }
                    Color.clear
                        .frame(width: geo.size.width * 0.68)
                        .contentShape(Rectangle())
                        .onTapGesture { handleRightTap() }
                }
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.22)
                        .updating($isPressHolding) { current, state, _ in
                            state = current
                        }
                )
            }
        }
    }

    /// Bubble-pop reveal slide: lets the bubble button stay tappable while background & side rails keep Instagram tap controls.
    private func storyBubbleRevealPage<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Color.clear
                        .frame(width: geo.size.width * 0.32)
                        .contentShape(Rectangle())
                        .onTapGesture { handleLeftTap() }
                    Color.clear
                        .frame(width: geo.size.width * 0.68)
                        .contentShape(Rectangle())
                        .onTapGesture { handleRightTap() }
                }
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.22)
                        .updating($isPressHolding) { current, state, _ in
                            state = current
                        }
                )
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    content()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)

            HStack {
                Color.clear
                    .frame(width: 24)
                    .contentShape(Rectangle())
                    .onTapGesture { handleLeftTap() }
                Spacer()
                Color.clear
                    .frame(width: 24)
                    .contentShape(Rectangle())
                    .onTapGesture { handleRightTap() }
            }
        }
    }

    /// Dedicated Map slide: full-screen left/right background tap zones + side rails + empty-map tap forwarding without scaling MapKit Metal layers.
    private var placesInteractiveSlidePage: some View {
        ZStack {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Color.clear
                        .frame(width: geo.size.width * 0.34)
                        .contentShape(Rectangle())
                        .onTapGesture { handleLeftTap() }
                    Color.clear
                        .frame(width: geo.size.width * 0.66)
                        .contentShape(Rectangle())
                        .onTapGesture { handleRightTap() }
                }
            }

            VStack(alignment: .leading, spacing: 12) {
                slideHeadline(
                    eyebrow: OHText("思い出のスポット", "回憶地點"),
                    title: report.topPlaces.first.map { OHText("いちばん訪れたのは「\($0.title)」", "最常去的地方是「\($0.title)」") }
                        ?? (partnerName.map { OHText("\($0)と行った場所", "和\($0)去過的地方") } ?? OHText("ふたりで行った場所", "兩人去過的地方"))
                )
                .padding(.horizontal, 24)
                .allowsHitTesting(false)

                MemoriesInteractiveMapSurface(
                    pins: periodPins,
                    focusCoordinate: $mapFocusCoordinate,
                    cornerRadius: 24,
                    showsBorder: true,
                    showsFullScreenButton: false,
                    enableEmptyLocationFetch: false,
                    onEmptyMapTap: { point, size in
                        if point.x < size.width * 0.34 {
                            handleLeftTap()
                        } else {
                            handleRightTap()
                        }
                    },
                    onUserInteractionChanged: { active in
                        isMapInteracting = active
                    }
                )
                .environment(model)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 300, maxHeight: 440)
                .padding(.horizontal, 24)

                if !report.topPlaces.isEmpty {
                    RecapAnimatedBlock(delay: 0.35, animated: true) {
                        RecapTopPlacesSummaryStrip(places: report.topPlaces)
                    }
                    .padding(.horizontal, 24)
                    .allowsHitTesting(false)
                }

                Spacer(minLength: 0)
            }
            .padding(.top, 10)
        }
    }

    /// Interactive Best Shot slide: top/side rails advance/rewind while grid items stay freely selectable.
    private func storyEdgeRailPage<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ZStack {
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Color.clear
                        .frame(width: geo.size.width * 0.32)
                        .contentShape(Rectangle())
                        .onTapGesture { handleLeftTap() }
                    Color.clear
                        .frame(width: geo.size.width * 0.68)
                        .contentShape(Rectangle())
                        .onTapGesture { handleRightTap() }
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    content()
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)

            HStack {
                Color.clear
                    .frame(width: 24)
                    .contentShape(Rectangle())
                    .onTapGesture { handleLeftTap() }
                Spacer()
                Color.clear
                    .frame(width: 24)
                    .contentShape(Rectangle())
                    .onTapGesture { handleRightTap() }
            }
        }
    }

    /// Finale slide lets poster left-side tap go back/restart while action buttons remain fully clickable below.
    private func storyInteractiveActionPage<Poster: View, Actions: View>(
        @ViewBuilder poster: () -> Poster,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                ZStack {
                    poster()
                    GeometryReader { geo in
                        HStack(spacing: 0) {
                            Color.clear
                                .frame(width: geo.size.width * 0.34)
                                .contentShape(Rectangle())
                                .onTapGesture { handleLeftTap() }
                            Color.clear
                                .frame(width: geo.size.width * 0.66)
                                .contentShape(Rectangle())
                        }
                    }
                }

                actions()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
    }

    private func handleLeftTap() {
        let currentSlides = slides
        guard !currentSlides.isEmpty else { return }
        let idx = min(max(0, slide), currentSlides.count - 1)
        let activeKind = currentSlides[idx]

        if activeKind == .totalTimeReveal && isBubblePopPending {
            if slide > 0 {
                slideRestartEpoch = 0
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                    slide -= 1
                }
            }
            return
        }

        if progressTracker.currentElapsed >= 0.75 {
            progressTracker.reset()
            slideRestartEpoch += 1
            if activeKind == .totalTimeReveal {
                isBubblePopPending = true
            }
        } else if slide > 0 {
            slideRestartEpoch = 0
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
                slide -= 1
            }
        } else {
            progressTracker.reset()
            slideRestartEpoch += 1
        }
    }

    private func handleRightTap() {
        let next = min(max(0, slide + 1), slides.count - 1)
        guard next != slide else { return }
        slideRestartEpoch = 0
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.24)) {
            slide = next
        }
    }

    // MARK: - Slides

    private var introSlide: some View {
        RecapIntroSlideView(
            period: report.period,
            partnerName: partnerName
        )
    }

    private var bubblePopRevealSlide: some View {
        RecapBubblePopRevealSlideView(
            report: report,
            timeTogetherTitle: togetherTimeHeading,
            onPendingPopAppear: {
                isBubblePopPending = true
            },
            onPopped: {
                isBubblePopPending = false
            }
        )
    }

    private var coverSlide: some View {
        RecapCoverSlideView(
            report: report,
            timeTogetherTitle: togetherTimeHeading,
            animated: true
        )
    }

    @ViewBuilder
    private var calendarOrYearSlide: some View {
        switch report.period {
        case let .month(year, month):
            RecapMonthlyCalendarSlideView(
                year: year,
                month: month,
                metDays: report.metDays,
                partnerName: partnerName,
                animated: true
            )
        case .year:
            VStack(alignment: .leading, spacing: 14) {
                let bestMonth = report.monthlyBreakdown.max { $0.totalSeconds < $1.totalSeconds }
                slideHeadline(
                    eyebrow: OHText("1年間のあゆみ", "這一年的足跡"),
                    title: bestMonth.map {
                        $0.totalSeconds > 0
                            ? OHText("\($0.label)がいちばん一緒だったよ", "\($0.label)是我們相處最久的月份")
                            : (partnerName.map { OHText("1年間の\($0)との時間", "這一年和\($0)共度的時光") } ?? OHText("1年間のふたり時間", "這一年的兩人時光"))
                    } ?? OHText("1年間のふたり時間", "這一年的兩人時光")
                )
                RecapChartCard(
                    title: partnerName.map { OHText("月別の\($0)と過ごした時間", "每個月和\($0)相處的時間") } ?? OHText("月別のふたり時間", "每月相處時間"),
                    buckets: report.monthlyBreakdown.map { ($0.label, $0.totalSeconds) },
                    barColor: Self.skyAccent,
                    animated: true
                )
            }
        }
    }

    private var weekdaySlide: some View {
        let topDay = report.weekdayDistribution.max { $0.totalSeconds < $1.totalSeconds }
        let title: String = {
            if let topDay, topDay.totalSeconds > 0 {
                return OHText("\(topDay.shortLabel)曜日がいちばん長かったよ", "星期\(topDay.shortLabel)是我們相處最久的一天")
            }
            return OHText("曜日ごとの過ごし方", "一週裡的相處時光")
        }()
        return VStack(alignment: .leading, spacing: 14) {
            slideHeadline(eyebrow: OHText("曜日のリズム", "一週的節奏"), title: title)
            RecapChartCard(
                title: partnerName.map { OHText("曜日別の\($0)と過ごした時間", "一週中每天和\($0)相處的時間") } ?? OHText("曜日別のふたり時間", "一週中每天的相處時間"),
                buckets: report.weekdayDistribution.map { ($0.shortLabel, $0.totalSeconds) },
                barColor: Self.mintAccent,
                animated: true
            )
        }
    }

    private var timeOfDaySlide: some View {
        let peakBucket = report.timeOfDayDistribution.max { $0.totalSeconds < $1.totalSeconds }
        let title: String = {
            if let peakBucket, peakBucket.totalSeconds > 0 {
                return OHText("\(peakBucket.label)にいちばん会っていたよ", "我們在\(peakBucket.label)相處的時間最長")
            }
            return OHText("時間帯ごとの過ごし方", "每天各時段的相處時光")
        }()
        return VStack(alignment: .leading, spacing: 14) {
            slideHeadline(eyebrow: OHText("時間帯のリズム", "一天的節奏"), title: title)
            RecapTimeOfDayCard(
                title: partnerName.map { OHText("時間帯別の\($0)と過ごした時間", "各時段和\($0)相處的時間") } ?? OHText("時間帯別のふたり時間", "各時段的相處時間"),
                buckets: report.timeOfDayDistribution,
                animated: true
            )
        }
    }

    @ViewBuilder
    private var longestDaySlide: some View {
        if let day = report.longestDay {
            VStack(alignment: .leading, spacing: 14) {
                slideHeadline(
                    eyebrow: OHText("ベストデイ", "最特別的一天"),
                    title: partnerName.map { OHText("いちばん長く\($0)といた日", "和\($0)相處最久的一天") } ?? OHText("いちばん長く一緒にいた日", "相處最久的一天")
                )
                RecapLongestDayCard(day: day, animated: true)
            }
        }
    }

    private var memoriesSlide: some View {
        VStack(alignment: .leading, spacing: 14) {
            slideHeadline(eyebrow: OHText("ふたりの足あと", "兩人的足跡"), title: OHText("集まった思い出たち", "一起收藏的回憶"))
            RecapMemoriesCard(report: report, partnerName: partnerName, animated: true)
        }
    }

    private var bestShotSlide: some View {
        VStack(alignment: .leading, spacing: 14) {
            slideHeadline(
                eyebrow: OHText("ベストショット選択", "選出最佳照片"),
                title: OHText("いちばんお気に入りの1枚を選ぼう", "選一張最喜歡的照片吧"),
                subtitle: OHText("次のまとめカードの背景になります", "這張照片會成為下一張回顧卡的背景")
            )

            RecapAnimatedBlock(delay: 0.22, animated: true) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(report.featuredPhotoIDs.prefix(18), id: \.self) { id in
                        let isSelected = activeBestShotID == id
                        Button {
                            selectBestShot(id)
                        } label: {
                            RecapThumbnail(id: id)
                                .overlay {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(Self.coralAccent, lineWidth: 3)
                                    }
                                }
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: isSelected ? "heart.circle.fill" : "circle")
                                        .font(.system(size: 18, weight: .bold))
                                        .foregroundStyle(isSelected ? Self.coralAccent : .white.opacity(0.85), .white)
                                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                                        .padding(5)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(OHText("ベストショット候補", "最佳照片候選"))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(12)
                .recapBrightCard()
            }

            RecapAnimatedBlock(delay: 0.62, animated: true) {
                Button {
                    handleRightTap()
                } label: {
                    Text(OHText("この1枚でまとめを見る", "用這張照片製作回顧"))
                        .font(FoamFont.bold(15, relativeTo: .body))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(
                            LinearGradient(colors: [Self.coralAccent, Self.skyAccent], startPoint: .leading, endPoint: .trailing),
                            in: Capsule()
                        )
                        .shadow(color: Self.coralAccent.opacity(0.25), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var finalePosterSection: some View {
        RecapAnimatedBlock(delay: 0.20, animated: true) {
            CoupleRecapSharePosterView(
                report: report,
                backgroundImage: currentPoster?.background,
                timeTogetherTitle: togetherTimeHeading
            )
        }
    }

    private var finaleActionsSection: some View {
        RecapAnimatedBlock(delay: 0.62, animated: true) {
            VStack(spacing: 10) {
                if let shareImage {
                    ShareLink(item: shareImage, preview: SharePreview(report.period.subtitle, image: shareImage)) {
                        Label(OHText("このカードをシェア", "分享這張卡片"), systemImage: "square.and.arrow.up")
                            .font(FoamFont.bold(16, relativeTo: .body))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(
                                LinearGradient(colors: [Self.coralAccent, Self.skyAccent], startPoint: .leading, endPoint: .trailing),
                                in: Capsule()
                            )
                            .shadow(color: Self.coralAccent.opacity(0.26), radius: 10, y: 4)
                    }
                }

                HStack(spacing: 10) {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                            showsDashboard = true
                        }
                    } label: {
                        Label(OHText("詳しく見る", "查看詳情"), systemImage: "list.bullet.rectangle")
                            .font(FoamFont.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(Self.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(Color.white.opacity(0.90), in: Capsule())
                            .overlay { Capsule().strokeBorder(Color.white, lineWidth: 1) }
                            .shadow(color: Self.ink.opacity(0.08), radius: 5, y: 2)
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                            slide = 0
                            replayEpoch += 1
                            slideRestartEpoch = 0
                            isBubblePopPending = false
                            isMapInteracting = false
                            isBestShotInteracted = false
                        }
                    } label: {
                        Label(OHText("もう一度見る", "再看一次"), systemImage: "arrow.counterclockwise")
                            .font(FoamFont.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(Self.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(Color.white.opacity(0.90), in: Capsule())
                            .overlay { Capsule().strokeBorder(Color.white, lineWidth: 1) }
                            .shadow(color: Self.ink.opacity(0.08), radius: 5, y: 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Full Data Dashboard ("詳しく見る")

    private var dashboardBody: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                RecapCoverSlideView(
                    report: report,
                    timeTogetherTitle: togetherTimeHeading,
                    animated: false,
                    includeExtraSessionMetrics: true
                )

                switch report.period {
                case let .month(year, month):
                    RecapMonthlyCalendarSlideView(
                        year: year,
                        month: month,
                        metDays: report.metDays,
                        partnerName: partnerName,
                        animated: false
                    )
                case .year:
                    RecapChartCard(
                        title: partnerName.map { OHText("月別の\($0)と過ごした時間", "每個月和\($0)相處的時間") } ?? OHText("月別のふたり時間", "每月相處時間"),
                        buckets: report.monthlyBreakdown.map { ($0.label, $0.totalSeconds) },
                        barColor: Self.skyAccent,
                        animated: false
                    )
                }

                RecapChartCard(
                    title: partnerName.map { OHText("曜日別の\($0)と過ごした時間", "一週中每天和\($0)相處的時間") } ?? OHText("曜日別のふたり時間", "一週中每天的相處時間"),
                    buckets: report.weekdayDistribution.map { ($0.shortLabel, $0.totalSeconds) },
                    barColor: Self.mintAccent,
                    animated: false
                )
                RecapTimeOfDayCard(
                    title: partnerName.map { OHText("時間帯別の\($0)と過ごした時間", "各時段和\($0)相處的時間") } ?? OHText("時間帯別のふたり時間", "各時段的相處時間"),
                    buckets: report.timeOfDayDistribution,
                    animated: false
                )
                if let day = report.longestDay {
                    RecapLongestDayCard(day: day, animated: false)
                }
                if !periodPins.isEmpty || !report.allPlaces.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(OHText("思い出のスポット", "回憶地點"))
                            .font(FoamFont.bold(16, relativeTo: .headline))
                            .foregroundStyle(Self.ink)

                        if !periodPins.isEmpty {
                            MemoriesInteractiveMapSurface(
                                pins: periodPins,
                                focusCoordinate: $mapFocusCoordinate,
                                cornerRadius: 18,
                                showsBorder: true,
                                showsFullScreenButton: false,
                                enableEmptyLocationFetch: false
                            )
                            .environment(model)
                            .frame(height: 260)
                        }

                        ForEach(report.allPlaces) { spot in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(spot.title)
                                        .font(FoamFont.bold(15, relativeTo: .headline))
                                    Spacer()
                                    Text(OHText("\(spot.visitCount)回", "\(spot.visitCount) 次"))
                                        .font(FoamFont.bold(14, relativeTo: .subheadline))
                                }
                                if let subtitle = spot.subtitle {
                                    Text(subtitle)
                                        .font(FoamFont.medium(12, relativeTo: .caption))
                                        .foregroundStyle(Self.ink.opacity(0.62))
                                }
                                Text(OHText("推定 \(recapDuration(spot.totalSeconds)) · 写真 \(spot.photoCount)枚", "約 \(recapDuration(spot.totalSeconds)) · \(spot.photoCount) 張照片"))
                                    .font(FoamFont.medium(12, relativeTo: .caption))
                                    .foregroundStyle(Self.ink.opacity(0.62))
                            }
                            if spot.id != report.allPlaces.last?.id {
                                Divider().overlay(Self.ink.opacity(0.08))
                            }
                        }
                    }
                    .padding(16)
                    .recapBrightCard()
                }
                RecapMemoriesCard(report: report, partnerName: partnerName, animated: false)
                if !report.featuredPhotoIDs.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(OHText("思い出の写真（\(report.photoCount)枚）", "回憶照片（\(report.photoCount) 張）"))
                            .font(FoamFont.bold(16, relativeTo: .headline))
                            .foregroundStyle(Self.ink)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                            ForEach(report.featuredPhotoIDs.prefix(24), id: \.self) { id in
                                RecapThumbnail(id: id)
                            }
                        }
                    }
                    .padding(16)
                    .recapBrightCard()
                }

                if !report.dayHighlights.isEmpty {
                    Text(OHText("日ごとの記録", "每日紀錄"))
                        .font(FoamFont.bold(18, relativeTo: .title3))
                        .foregroundStyle(Self.ink)
                        .padding(.top, 4)

                    ForEach(report.dayHighlights.reversed()) { day in
                        RecapDayHighlightRow(day: day)
                            .padding(14)
                            .recapBrightCard()
                    }
                }
            }
            .padding(18)
        }
        .id(selectedPeriod)
    }

    private func slideHeadline(eyebrow: String, title: String, subtitle: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(eyebrow)
                .font(FoamFont.bold(12, relativeTo: .caption))
                .foregroundStyle(Self.coralAccent)
            Text(title)
                .font(FoamFont.bold(22, relativeTo: .title2))
                .foregroundStyle(Self.ink)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(FoamFont.medium(13, relativeTo: .footnote))
                    .foregroundStyle(Self.ink.opacity(0.68))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @MainActor private func renderPoster(key: RecapPosterKey, background: UIImage?) {
        let posterView = CoupleRecapSharePosterView(
            report: report,
            backgroundImage: background,
            timeTogetherTitle: key.heading
        )
        .frame(width: 340)
        .environment(\.colorScheme, .light)
        .environment(\.dynamicTypeSize, .medium)
        let renderer = ImageRenderer(content: posterView)
        renderer.scale = 3
        guard let image = renderer.uiImage else { return }
        // Keep recently selected cards ready for toggling the best shot or period.
        if posters.count == 3 { posters.removeFirst() }
        posters.append(RecapPoster(key: key, background: background, shareImage: Image(uiImage: image)))
    }
}

// MARK: - Video-Style Auto-Play Progress Bar

@MainActor
private final class RecapProgressTracker {
    private var accumulated: TimeInterval = 0
    private var segmentStart: Date?

    var currentElapsed: TimeInterval {
        accumulated + (segmentStart.map { max(0, Date.now.timeIntervalSince($0)) } ?? 0)
    }

    func reset() {
        accumulated = 0
        segmentStart = nil
    }

    func start(from elapsed: TimeInterval) {
        accumulated = elapsed
        segmentStart = .now
    }

    func pause(clampingTo duration: TimeInterval) -> TimeInterval {
        let value = min(duration, currentElapsed)
        accumulated = value
        segmentStart = nil
        return value
    }

    func finish(duration: TimeInterval) {
        accumulated = duration
        segmentStart = nil
    }
}

private struct RecapStoryProgressBar: View {
    let count: Int
    let currentIndex: Int
    let duration: TimeInterval
    let isPaused: Bool
    let isLastSlide: Bool
    let replayToken: String
    let reduceMotion: Bool
    let tracker: RecapProgressTracker
    let onAutoAdvance: () -> Void

    @State private var activeProgress: CGFloat = 0
    @State private var accumulatedElapsed: TimeInterval = 0
    @State private var segmentStartDate: Date?
    @State private var advanceTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { index in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(FoamTheme.ink.opacity(0.16))

                    Capsule()
                        .fill(FoamTheme.ink.opacity(0.84))
                        .scaleEffect(x: fillFraction(for: index), y: 1, anchor: .leading)
                }
                .frame(height: 3.5)
            }
        }
        .accessibilityHidden(true)
        .onAppear {
            restartSegment()
        }
        .onChange(of: currentIndex) {
            restartSegment()
        }
        .onChange(of: replayToken) {
            restartSegment()
        }
        .onChange(of: isPaused) { _, paused in
            if paused {
                pauseSegment()
            } else {
                resumeSegment()
            }
        }
        .onDisappear {
            advanceTask?.cancel()
            advanceTask = nil
        }
    }

    private func fillFraction(for index: Int) -> CGFloat {
        if index < currentIndex { return 1 }
        if index > currentIndex { return 0 }
        return activeProgress
    }

    private func restartSegment() {
        advanceTask?.cancel()
        advanceTask = nil
        accumulatedElapsed = 0
        segmentStartDate = nil
        tracker.reset()

        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            activeProgress = 0
        }

        if !isPaused {
            resumeSegment()
        }
    }

    private func pauseSegment() {
        advanceTask?.cancel()
        advanceTask = nil
        if let start = segmentStartDate {
            accumulatedElapsed = min(duration, accumulatedElapsed + max(0, Date.now.timeIntervalSince(start)))
            segmentStartDate = nil
        }
        accumulatedElapsed = tracker.pause(clampingTo: duration)
        let fraction = duration > 0 ? min(1.0, max(0.0, accumulatedElapsed / duration)) : 1.0
        var snap = Transaction()
        snap.disablesAnimations = true
        withTransaction(snap) {
            activeProgress = CGFloat(fraction)
        }
    }

    private func resumeSegment() {
        advanceTask?.cancel()
        let remaining = max(0, duration - accumulatedElapsed)
        guard remaining > 0.02 else {
            activeProgress = 1
            tracker.finish(duration: duration)
            if !isLastSlide {
                onAutoAdvance()
            }
            return
        }
        segmentStartDate = .now
        tracker.start(from: accumulatedElapsed)
        if reduceMotion {
            activeProgress = 1
        } else {
            withAnimation(.linear(duration: remaining)) {
                activeProgress = 1
            }
        }
        advanceTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, !isPaused else { return }
            accumulatedElapsed = duration
            segmentStartDate = nil
            tracker.finish(duration: duration)
            if !isLastSlide {
                onAutoAdvance()
            }
        }
    }
}

// MARK: - Staged Slides & Subviews

private struct RecapAnimatedBlock<Content: View>: View {
    let delay: Double
    let animated: Bool
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealed = false

    var body: some View {
        let show = !animated || reduceMotion || revealed
        content()
            .opacity(show ? 1 : 0)
            .offset(y: show ? 0 : 14)
            .scaleEffect(show ? 1 : 0.97)
            .onAppear {
                guard animated, !reduceMotion, !revealed else { return }
                withAnimation(.spring(response: 0.60, dampingFraction: 0.82).delay(delay)) {
                    revealed = true
                }
            }
    }
}

private struct RecapIntroSlideView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let period: CoupleRecapPeriod
    let partnerName: String?

    @State private var stage = 0

    private var effectiveStage: Int {
        reduceMotion ? 3 : stage
    }

    private var isCurrentPeriod: Bool {
        let now = CalendarDateValue(date: .now)
        switch period {
        case let .month(year, month):
            return year == now.year && month == now.month
        case let .year(year):
            return year == now.year
        }
    }

    private var heroHeadline: String {
        switch period {
        case let .month(year, month):
            if isCurrentPeriod { return OHText("今月の Recap！", "本月回顧！") }
            let nowYear = CalendarDateValue(date: .now).year
            return year == nowYear ? OHText("\(month)月の Recap！", "\(month) 月回顧！") : OHText("\(year)年\(month)月の Recap！", "\(year) 年 \(month) 月回顧！")
        case let .year(year):
            return isCurrentPeriod ? OHText("今年の Recap！", "今年回顧！") : OHText("\(year)年の Recap！", "\(year) 年回顧！")
        }
    }

    private var periodWord: String {
        switch period {
        case .month:
            isCurrentPeriod ? OHText("今月", "這個月") : period.shortLabel
        case .year:
            isCurrentPeriod ? "今年" : period.shortLabel
        }
    }

    var body: some View {
        ZStack {
            RecapFloatingBubblesBackdrop(animated: !reduceMotion)
                .allowsHitTesting(false)

            VStack(spacing: 22) {
                Spacer(minLength: 18)

                if effectiveStage >= 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .bold))
                        Text(period.title)
                    }
                    .font(FoamFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(Color(red: 0.94, green: 0.44, blue: 0.56))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.90), in: Capsule())
                    .overlay { Capsule().strokeBorder(Color.white, lineWidth: 1) }
                    .shadow(color: FoamTheme.ink.opacity(0.06), radius: 8, y: 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }

                if effectiveStage >= 1 {
                    Text(heroHeadline)
                        .font(FoamFont.bold(34, relativeTo: .largeTitle))
                        .foregroundStyle(FoamTheme.ink)
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.92)),
                            removal: .opacity
                        ))
                }

                if effectiveStage >= 2 {
                    Text(
                        partnerName.map { OHText("\($0)と過ごした\(periodWord)を\nいっしょに振り返ってみよう！", "一起來回顧和\($0)共度的\n\(periodWord)吧！") }
                            ?? OHText("\(periodWord)のふたりの時間を\nいっしょに振り返ってみよう！", "一起來回顧\(periodWord)的\n兩人時光吧！")
                    )
                    .font(FoamFont.bold(17, relativeTo: .headline))
                    .foregroundStyle(FoamTheme.ink.opacity(0.76))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .bottom)),
                        removal: .opacity
                    ))
                }

                if effectiveStage >= 3 {
                    FoamMascotPairScene(
                        isTogether: true,
                        isPaired: model.snapshot.isPaired,
                        localColor: model.localBubbleColor,
                        localExpression: model.localBubbleExpression,
                        localExpressionRotation: model.localBubbleExpressionRotation,
                        localDecorations: model.localBubbleDecorations,
                        partnerColor: model.partnerBubbleColor,
                        partnerExpression: model.partnerBubbleExpression,
                        partnerExpressionRotation: model.partnerBubbleExpressionRotation,
                        partnerDecorations: model.partnerBubbleDecorations,
                        bubbleSize: 72,
                        animated: !reduceMotion,
                        glowLayoutSize: 112
                    )
                    .padding(.top, 10)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.72)),
                        removal: .opacity
                    ))
                }

                Spacer(minLength: 24)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
        }
        .frame(minHeight: 420)
        .allowsHitTesting(false)
        .task {
            guard !reduceMotion else {
                stage = 3
                return
            }
            stage = 0
            let steps: [(UInt64, Int)] = [(360, 1), (520, 2), (520, 3)]
            for (ms, nextStage) in steps {
                try? await Task.sleep(for: .milliseconds(ms))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.56, dampingFraction: 0.78)) {
                    stage = nextStage
                }
            }
        }
    }
}

private struct RecapFloatingBubblesBackdrop: View {
    let animated: Bool
    @State private var floatUp = false

    private let specs: [(x: CGFloat, y: CGFloat, size: CGFloat, seed: Double)] = [
        (-120, -140, 42, 1.2),
        (118, -118, 34, 2.7),
        (-132, 74, 30, 4.1),
        (124, 96, 46, 5.5),
        (10, -180, 24, 6.8)
    ]

    var body: some View {
        ZStack {
            ForEach(specs.indices, id: \.self) { index in
                let spec = specs[index]
                SoapBubbleSurface(
                    cornerStyle: .capsule,
                    prominence: .standard,
                    isTogether: index.isMultiple(of: 2),
                    seed: spec.seed,
                    wobbleScale: 0.9,
                    animated: false
                )
                .frame(width: spec.size, height: spec.size)
                .offset(x: spec.x, y: spec.y + (animated && floatUp ? -10 : 8))
                .opacity(0.68)
            }
        }
        .onAppear {
            guard animated else { return }
            withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
                floatUp = true
            }
        }
    }
}

private struct RecapBubblePopRevealSlideView: View {
    let report: CoupleRecapReport
    let timeTogetherTitle: String
    let onPendingPopAppear: () -> Void
    let onPopped: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tapCount = 0
    @State private var isPopped = false
    @State private var revealStage = 0
    @State private var bubbleSquish: Double = 0
    @State private var showBurst = false
    @State private var feedback = RecapBubbleFeedbackEngine()

    private var requiredTaps: Int { reduceMotion ? 1 : 5 }

    private var bubbleHint: String {
        switch tapCount {
        case 0: OHText("タップして割ろう！", "點一下戳破泡泡！")
        case 1: OHText("ポンッ！もう1回！", "啵！再來一次！")
        case 2: OHText("ふくらんできた！", "泡泡變大了！")
        case 3: OHText("あと少し！", "就差一點了！")
        default: OHText("ラスト1回！！", "最後一下！")
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 12) {
                Text(report.period.subtitle)
                    .font(FoamFont.bold(15, relativeTo: .subheadline))
                    .foregroundStyle(Color(red: 0.94, green: 0.44, blue: 0.56))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color(red: 0.94, green: 0.44, blue: 0.56).opacity(0.12), in: Capsule())
                    .allowsHitTesting(false)

                Text(timeTogetherTitle)
                    .font(FoamFont.medium(15, relativeTo: .body))
                    .foregroundStyle(FoamTheme.ink.opacity(0.68))
                    .allowsHitTesting(false)

                ZStack {
                    Text(recapDuration(report.totalSeconds))
                        .font(FoamFont.bold(44, relativeTo: .largeTitle))
                        .foregroundStyle(FoamTheme.ink)
                        .monospacedDigit()
                        .minimumScaleFactor(0.65)
                        .lineLimit(1)
                        .scaleEffect(isPopped ? 1.0 : 0.62)
                        .opacity(isPopped ? 1.0 : 0.0)
                        .allowsHitTesting(false)

                    if showBurst && !reduceMotion {
                        RecapBubbleBurstOverlay()
                            .allowsHitTesting(false)
                    }

                    if !isPopped {
                        Button {
                            handleBubbleTap()
                        } label: {
                            VStack(spacing: 10) {
                                ZStack {
                                    SoapBubbleSurface(
                                        cornerStyle: .capsule,
                                        prominence: .vivid,
                                        isTogether: true,
                                        seed: 3.7 + Double(tapCount) * 0.35,
                                        wobbleScale: 1.25 + Double(tapCount) * 0.14,
                                        animated: !reduceMotion,
                                        squish: bubbleSquish,
                                        milkyFillOpacity: 0.34
                                    )
                                    .frame(width: 224, height: 106)

                                    HStack(spacing: 6) {
                                        Image(systemName: tapCount >= 3 ? "sparkles" : "hand.tap.fill")
                                            .font(.system(size: 15, weight: .bold))
                                        Text(bubbleHint)
                                            .font(FoamFont.bold(16, relativeTo: .headline))
                                    }
                                    .foregroundStyle(FoamTheme.ink)
                                }
                                .scaleEffect(1.0 + CGFloat(tapCount) * 0.055)
                                .rotationEffect(.degrees(tapCount == 0 ? 0 : (tapCount.isMultiple(of: 2) ? -2.2 : 2.2)))

                                HStack(spacing: 6) {
                                    ForEach(0..<requiredTaps, id: \.self) { dotIndex in
                                        Circle()
                                            .fill(
                                                dotIndex < tapCount
                                                    ? Color(red: 0.94, green: 0.44, blue: 0.56)
                                                    : FoamTheme.ink.opacity(0.16)
                                            )
                                            .frame(width: 7, height: 7)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(OHText("シャボン玉を連打して時間を表示（\(tapCount)/\(requiredTaps)）", "連續點按泡泡來顯示時間（\(tapCount)/\(requiredTaps)）"))
                        .transition(.scale(scale: 1.25).combined(with: .opacity))
                    }
                }
                .frame(minHeight: 146)
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .recapBrightCard()

            VStack(spacing: 10) {
                if revealStage >= 1 {
                    metricRowCard(
                        title: OHText("これまでの累計時間", "累計相處時間"),
                        value: recapDuration(max(report.cumulativeSeconds, report.totalSeconds)),
                        detail: nil,
                        icon: "hourglass.bottomhalf.filled",
                        tint: Color(red: 0.56, green: 0.44, blue: 0.92)
                    )
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.95)),
                        removal: .opacity
                    ))
                }

                HStack(spacing: 10) {
                    if revealStage >= 2 {
                        metricBox(
                            title: OHText("会えた日", "見面天數"),
                            value: OHText("\(report.metDays)日", "\(report.metDays) 天"),
                            detail: OHText("\(report.totalDaysInPeriod)日中", "共 \(report.totalDaysInPeriod) 天"),
                            tint: Color(red: 0.18, green: 0.70, blue: 0.56)
                        )
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.95)),
                            removal: .opacity
                        ))
                    }
                    if revealStage >= 3 {
                        metricBox(
                            title: OHText("会った回数", "見面次數"),
                            value: OHText("\(report.encounterCount)回", "\(report.encounterCount) 次"),
                            detail: nil,
                            tint: Color(red: 0.28, green: 0.58, blue: 0.94)
                        )
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.95)),
                            removal: .opacity
                        ))
                    }
                }
            }
            .allowsHitTesting(false)
        }
        .onAppear {
            feedback.prepare()
            if !isPopped {
                onPendingPopAppear()
            }
        }
        .onDisappear {
            feedback.stop()
        }
        .task(id: isPopped) {
            guard isPopped else {
                revealStage = 0
                return
            }
            guard !reduceMotion else {
                revealStage = 3
                return
            }
            let steps: [(UInt64, Int)] = [(650, 1), (600, 2), (600, 3)]
            for (ms, nextStage) in steps {
                try? await Task.sleep(for: .milliseconds(ms))
                guard !Task.isCancelled else { return }
                feedback.playRevealChime(stage: nextStage)
                withAnimation(.spring(response: 0.56, dampingFraction: 0.80)) {
                    revealStage = nextStage
                }
            }
        }
    }

    private func handleBubbleTap() {
        guard !isPopped else { return }
        let nextCount = tapCount + 1
        if nextCount >= requiredTaps {
            feedback.playPop()
            showBurst = true
            withAnimation(reduceMotion ? nil : .spring(response: 0.56, dampingFraction: 0.66)) {
                tapCount = nextCount
                isPopped = true
            }
            onPopped()
        } else {
            feedback.playTap(step: nextCount, total: requiredTaps)
            withAnimation(.spring(response: 0.22, dampingFraction: 0.52)) {
                tapCount = nextCount
                bubbleSquish = 0.09
            }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(110))
                withAnimation(.spring(response: 0.35, dampingFraction: 0.58)) {
                    bubbleSquish = 0
                }
            }
        }
    }

    private func metricRowCard(title: String, value: String, detail: String?, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(tint, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(FoamFont.bold(12, relativeTo: .caption))
                    .foregroundStyle(tint)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(value)
                        .font(FoamFont.bold(22, relativeTo: .title3))
                        .foregroundStyle(FoamTheme.ink)
                        .monospacedDigit()
                    if let detail {
                        Text(detail)
                            .font(FoamFont.medium(12, relativeTo: .caption2))
                            .foregroundStyle(FoamTheme.ink.opacity(0.55))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .recapBrightCard()
    }

    private func metricBox(title: String, value: String, detail: String?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(FoamFont.bold(12, relativeTo: .caption))
                .foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(FoamFont.bold(20, relativeTo: .title3))
                    .foregroundStyle(FoamTheme.ink)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                if let detail {
                    Text(detail)
                        .font(FoamFont.medium(11.5, relativeTo: .caption2))
                        .foregroundStyle(FoamTheme.ink.opacity(0.55))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .recapBrightCard()
    }
}

private struct RecapBubbleBurstOverlay: View {
    @State private var expand = false

    private let dropletAngles: [Double] = stride(from: 0.0, to: 360.0, by: 30.0).map { $0 }

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(
                    AngularGradient(
                        colors: [
                            Color.white,
                            Color(red: 0.58, green: 0.88, blue: 1.0),
                            Color(red: 1.0, green: 0.72, blue: 0.88),
                            Color.white
                        ],
                        center: .center
                    ),
                    lineWidth: expand ? 1 : 4
                )
                .frame(width: expand ? 260 : 88, height: expand ? 260 : 88)
                .opacity(expand ? 0 : 0.9)

            ForEach(dropletAngles.indices, id: \.self) { idx in
                let rad = dropletAngles[idx] * .pi / 180.0
                let radius: CGFloat = expand ? (idx.isMultiple(of: 2) ? 116 : 86) : 20
                let dropletSize: CGFloat = idx.isMultiple(of: 3) ? 12 : 8
                Circle()
                    .fill(
                        idx.isMultiple(of: 2)
                            ? Color(red: 1.0, green: 0.68, blue: 0.84)
                            : Color(red: 0.56, green: 0.88, blue: 1.0)
                    )
                    .frame(width: dropletSize, height: dropletSize)
                    .offset(
                        x: CGFloat(cos(rad)) * radius,
                        y: CGFloat(sin(rad)) * radius * 0.72
                    )
                    .opacity(expand ? 0 : 0.95)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.65)) {
                expand = true
            }
        }
    }
}

/// Synthesizes tactile CoreHaptics + playful soap-bubble AVAudioEngine sound effects for the Recap bubble pop reveal.
@MainActor
private final class RecapBubbleFeedbackEngine {
    private var hapticEngine: CHHapticEngine?
    private var hapticStarted = false
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private let sampleRate: Double = 44_100
    private lazy var audioFormat = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)

    private let softImpact = UIImpactFeedbackGenerator(style: .soft)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let heavyImpact = UIImpactFeedbackGenerator(style: .heavy)
    private let notificationImpact = UINotificationFeedbackGenerator()

    func prepare() {
        softImpact.prepare()
        mediumImpact.prepare()
        heavyImpact.prepare()
        notificationImpact.prepare()
        ensureHapticEngine()
        ensureAudioEngine()
    }

    func stop() {
        playerNode?.stop()
        audioEngine?.stop()
        audioEngine = nil
        playerNode = nil
        if let hapticEngine {
            hapticEngine.stop()
        }
        hapticEngine = nil
        hapticStarted = false
    }

    func playTap(step: Int, total: Int) {
        let clampedStep = max(1, step)
        let progress = Double(min(clampedStep, max(1, total))) / Double(max(1, total))

        // Rising pitch-bend droplet "bloop!" sound
        let baseFreq = 330.0 + Double(clampedStep - 1) * 95.0
        let gain = Float(min(0.45, 0.28 + 0.045 * Double(clampedStep)))
        playBuffer(synthesizedDropletBuffer(baseFreq: baseFreq, sweepHz: 165.0 + progress * 90.0, duration: 0.115, gain: gain))

        // Rising CoreHaptics transient + elastic swell
        let intensity = Float(min(1.0, 0.48 + 0.14 * Double(clampedStep - 1)))
        let sharpness = Float(min(0.92, 0.30 + 0.17 * Double(clampedStep - 1)))
        let played = playHapticEvents([
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
                ],
                relativeTime: 0
            ),
            CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity * 0.55),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: max(0.18, sharpness - 0.15))
                ],
                relativeTime: 0.015,
                duration: 0.065
            )
        ])
        if !played {
            if clampedStep >= 3 {
                mediumImpact.impactOccurred(intensity: CGFloat(intensity))
            } else {
                softImpact.impactOccurred(intensity: CGFloat(intensity))
            }
        }
    }

    func playPop() {
        playBuffer(synthesizedPopAndChimeBuffer())

        // Snap + deep burst thump + three sparkling trailing ticks
        let played = playHapticEvents([
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.96)
                ],
                relativeTime: 0
            ),
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.95),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.26)
                ],
                relativeTime: 0.036
            ),
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.52),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.72)
                ],
                relativeTime: 0.115
            ),
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.42),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.78)
                ],
                relativeTime: 0.195
            ),
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.34),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.84)
                ],
                relativeTime: 0.285
            )
        ])
        if !played {
            notificationImpact.notificationOccurred(.success)
            heavyImpact.impactOccurred()
        }
    }

    func playRevealChime(stage: Int) {
        let freq: Double = switch stage {
        case 1: 587.33
        case 2: 659.25
        default: 783.99
        }
        playBuffer(synthesizedBellBuffer(freq: freq, duration: 0.22, gain: 0.14))

        let played = playHapticEvents([
            CHHapticEvent(
                eventType: .hapticTransient,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.42),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.62)
                ],
                relativeTime: 0
            )
        ])
        if !played {
            softImpact.impactOccurred(intensity: 0.6)
        }
    }

    private func ensureHapticEngine() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        if hapticEngine == nil {
            do {
                let engine = try CHHapticEngine()
                engine.playsHapticsOnly = true
                engine.isAutoShutdownEnabled = false
                engine.resetHandler = { [weak self] in
                    Task { @MainActor [weak self] in
                        self?.restartHapticEngine()
                    }
                }
                engine.stoppedHandler = { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.hapticStarted = false
                    }
                }
                hapticEngine = engine
            } catch {
                hapticEngine = nil
                return
            }
        }
        if !hapticStarted, let hapticEngine {
            do {
                try hapticEngine.start()
                hapticStarted = true
            } catch {
                hapticStarted = false
            }
        }
    }

    private func restartHapticEngine() {
        guard let hapticEngine else { return }
        do {
            try hapticEngine.start()
            hapticStarted = true
        } catch {
            hapticStarted = false
        }
    }

    private func playHapticEvents(_ events: [CHHapticEvent]) -> Bool {
        ensureHapticEngine()
        guard let hapticEngine, hapticStarted else { return false }
        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try hapticEngine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            return false
        }
    }

    private func ensureAudioEngine() {
        guard let audioFormat else { return }
        if let audioEngine, let playerNode {
            if !audioEngine.isRunning {
                try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
                try? AVAudioSession.sharedInstance().setActive(true)
                try? audioEngine.start()
            }
            if !playerNode.isPlaying {
                playerNode.play()
            }
            return
        }

        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, options: [.mixWithOthers])
        try? session.setActive(true)

        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: audioFormat)
        engine.prepare()
        do {
            try engine.start()
            node.play()
            audioEngine = engine
            playerNode = node
        } catch {
            audioEngine = nil
            playerNode = nil
        }
    }

    private func playBuffer(_ buffer: AVAudioPCMBuffer?) {
        guard let buffer else { return }
        ensureAudioEngine()
        guard let playerNode else { return }
        playerNode.scheduleBuffer(buffer, completionHandler: nil)
        if !playerNode.isPlaying {
            playerNode.play()
        }
    }

    private func synthesizedDropletBuffer(baseFreq: Double, sweepHz: Double, duration: Double, gain: Float) -> AVAudioPCMBuffer? {
        guard let audioFormat else { return nil }
        let frameCount = AVAudioFrameCount(max(1, Int(duration * sampleRate)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: frameCount),
              let samples = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = frameCount

        var phase = 0.0
        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            let freq = baseFreq + sweepHz * (1.0 - exp(-t * 28.0))
            phase += 2.0 * .pi * freq / sampleRate
            let attack = min(1.0, t / 0.004)
            let decay = exp(-t * 30.0)
            let tailFade = min(1.0, max(0.0, (duration - t) / 0.015))
            let wave = 0.72 * sin(phase) + 0.16 * sin(2.0 * phase) + 0.12 * sin(0.5 * phase)
            samples[i] = Float(wave * attack * decay * tailFade) * gain
        }
        return buffer
    }

    private func synthesizedPopAndChimeBuffer() -> AVAudioPCMBuffer? {
        guard let audioFormat else { return nil }
        let duration = 0.44
        let frameCount = AVAudioFrameCount(Int(duration * sampleRate))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: frameCount),
              let samples = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = frameCount

        let chimeNotes: [(onset: Double, freq: Double, amp: Double)] = [
            (0.025, 1046.50, 0.14),
            (0.055, 1318.51, 0.13),
            (0.085, 1567.98, 0.12),
            (0.118, 1975.53, 0.10),
            (0.152, 2349.32, 0.09)
        ]

        var popPhase = 0.0
        var lcg: UInt64 = 0x5DEECE66D
        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            var sample = 0.0

            if t < 0.06 {
                let popFreq = 180.0 + 740.0 * exp(-t * 95.0)
                popPhase += 2.0 * .pi * popFreq / sampleRate
                let popEnv = min(1.0, t / 0.0015) * exp(-t * 72.0)
                lcg = lcg &* 6364136223846793005 &+ 1
                let noise = (Double((lcg >> 33) & 0xFFFF) / 32768.0) - 1.0
                let airEnv = min(1.0, t / 0.001) * exp(-t * 145.0)
                sample += 0.34 * sin(popPhase) * popEnv + 0.12 * noise * airEnv
            }

            for note in chimeNotes where t >= note.onset {
                let dt = t - note.onset
                let attack = min(1.0, dt / 0.005)
                let decay = exp(-dt * 9.5)
                let bell = sin(2.0 * .pi * note.freq * dt) + 0.18 * sin(4.0 * .pi * note.freq * dt)
                sample += note.amp * bell * attack * decay
            }

            let tailFade = min(1.0, max(0.0, (duration - t) / 0.04))
            samples[i] = Float(tanh(sample * 1.15) * tailFade)
        }
        return buffer
    }

    private func synthesizedBellBuffer(freq: Double, duration: Double, gain: Float) -> AVAudioPCMBuffer? {
        guard let audioFormat else { return nil }
        let frameCount = AVAudioFrameCount(max(1, Int(duration * sampleRate)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audioFormat, frameCapacity: frameCount),
              let samples = buffer.floatChannelData?[0] else {
            return nil
        }
        buffer.frameLength = frameCount

        for i in 0..<Int(frameCount) {
            let t = Double(i) / sampleRate
            let attack = min(1.0, t / 0.006)
            let decay = exp(-t * 14.0)
            let tailFade = min(1.0, max(0.0, (duration - t) / 0.025))
            let wave = sin(2.0 * .pi * freq * t) + 0.22 * sin(4.0 * .pi * freq * t)
            samples[i] = Float(wave * attack * decay * tailFade) * gain
        }
        return buffer
    }
}

private struct RecapCoverSlideView: View {
    let report: CoupleRecapReport
    let timeTogetherTitle: String
    let animated: Bool
    var includeExtraSessionMetrics: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealStage = 0

    private var effectiveStage: Int {
        (!animated || reduceMotion) ? 3 : revealStage
    }

    var body: some View {
        VStack(spacing: 16) {
            if animated {
                Spacer(minLength: 6)
            }

            VStack(spacing: 14) {
                Text(report.period.subtitle)
                    .font(FoamFont.bold(15, relativeTo: .subheadline))
                    .foregroundStyle(Color(red: 0.94, green: 0.44, blue: 0.56))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color(red: 0.94, green: 0.44, blue: 0.56).opacity(0.12), in: Capsule())

                Text(timeTogetherTitle)
                    .font(FoamFont.medium(15, relativeTo: .body))
                    .foregroundStyle(FoamTheme.ink.opacity(0.68))

                Text(recapDuration(report.totalSeconds))
                    .font(FoamFont.bold(44, relativeTo: .largeTitle))
                    .foregroundStyle(FoamTheme.ink)
                    .monospacedDigit()
                    .minimumScaleFactor(0.65)
                    .lineLimit(1)
            }
            .padding(.vertical, 26)
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
            .recapBrightCard()

            VStack(spacing: 10) {
                if effectiveStage >= 1 {
                    metricRowCard(
                        title: OHText("これまでの累計時間", "累計相處時間"),
                        value: recapDuration(max(report.cumulativeSeconds, report.totalSeconds)),
                        detail: nil,
                        icon: "hourglass.bottomhalf.filled",
                        tint: Color(red: 0.56, green: 0.44, blue: 0.92)
                    )
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.96)),
                        removal: .opacity
                    ))
                }

                HStack(spacing: 10) {
                    if effectiveStage >= 2 {
                        metricBox(
                            title: OHText("会えた日", "見面天數"),
                            value: OHText("\(report.metDays)日", "\(report.metDays) 天"),
                            detail: OHText("\(report.totalDaysInPeriod)日中", "共 \(report.totalDaysInPeriod) 天"),
                            tint: Color(red: 0.18, green: 0.70, blue: 0.56)
                        )
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.96)),
                            removal: .opacity
                        ))
                    }
                    if effectiveStage >= 3 {
                        metricBox(
                            title: OHText("会った回数", "見面次數"),
                            value: OHText("\(report.encounterCount)回", "\(report.encounterCount) 次"),
                            detail: nil,
                            tint: Color(red: 0.28, green: 0.58, blue: 0.94)
                        )
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.96)),
                            removal: .opacity
                        ))
                    }
                }

                if includeExtraSessionMetrics {
                    HStack(spacing: 10) {
                        metricBox(
                            title: OHText("最長のひととき", "最長的一次"),
                            value: recapDuration(report.longestSessionSeconds),
                            detail: nil,
                            tint: Color(red: 0.94, green: 0.44, blue: 0.56)
                        )
                        metricBox(
                            title: OHText("1回あたり平均", "平均每次"),
                            value: recapDuration(report.averageSessionSeconds),
                            detail: nil,
                            tint: Color(red: 0.88, green: 0.58, blue: 0.16)
                        )
                    }
                }
            }
        }
        .task {
            guard animated, !reduceMotion else {
                revealStage = 3
                return
            }
            revealStage = 0
            let steps: [(UInt64, Int)] = [(1050, 1), (950, 2), (950, 3)]
            for (ms, nextStage) in steps {
                try? await Task.sleep(for: .milliseconds(ms))
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.48, dampingFraction: 0.80)) {
                    revealStage = nextStage
                }
            }
        }
    }

    private func metricRowCard(title: String, value: String, detail: String?, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(tint, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(FoamFont.bold(12, relativeTo: .caption))
                    .foregroundStyle(tint)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(value)
                        .font(FoamFont.bold(22, relativeTo: .title3))
                        .foregroundStyle(FoamTheme.ink)
                        .monospacedDigit()
                    if let detail {
                        Text(detail)
                            .font(FoamFont.medium(12, relativeTo: .caption2))
                            .foregroundStyle(FoamTheme.ink.opacity(0.55))
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .recapBrightCard()
    }

    private func metricBox(title: String, value: String, detail: String?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(FoamFont.bold(12, relativeTo: .caption))
                .foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(FoamFont.bold(20, relativeTo: .title3))
                    .foregroundStyle(FoamTheme.ink)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                if let detail {
                    Text(detail)
                        .font(FoamFont.medium(11.5, relativeTo: .caption2))
                        .foregroundStyle(FoamTheme.ink.opacity(0.55))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .recapBrightCard()
    }
}

private struct RecapMonthlyCalendarSlideView: View {
    let year: Int
    let month: Int
    let metDays: Int
    let partnerName: String?
    let animated: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var gridWidth: CGFloat = 310
    @State private var bubblesRevealed: Bool

    init(year: Int, month: Int, metDays: Int, partnerName: String?, animated: Bool) {
        self.year = year
        self.month = month
        self.metDays = metDays
        self.partnerName = partnerName
        self.animated = animated
        _bubblesRevealed = State(initialValue: !animated)
    }

    private var monthFirst: Date {
        CalendarDateValue(year: year, month: month, day: 1).toDate()
    }

    var body: some View {
        let titleText = partnerName.map { OHText("\(month)月は \(metDays)日 \($0)と過ごしたよ", "\(month) 月有 \(metDays) 天和\($0)一起度過") }
            ?? OHText("\(month)月は \(metDays)日 一緒に過ごしたよ", "\(month) 月有 \(metDays) 天一起度過")

        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(OHText("今月のカレンダー", "\(month) 月行事曆"))
                    .font(FoamFont.bold(12, relativeTo: .caption))
                    .foregroundStyle(Color(red: 0.18, green: 0.70, blue: 0.56))
                Text(titleText)
                    .font(FoamFont.bold(20, relativeTo: .title3))
                    .foregroundStyle(FoamTheme.ink)
            }

            CalendarMonthPageView(
                monthFirst: monthFirst,
                gridWidth: gridWidth,
                bubblesRevealed: (reduceMotion || !animated) ? true : bubblesRevealed,
                monthEpoch: 1,
                transitionDirection: 1,
                reduceMotion: reduceMotion,
                isInteractive: false,
                animateWobble: true,
                popPaceMultiplier: 1.0,
                popOrder: .chronological,
                canTapDay: { false },
                onSelectDay: { _ in }
            )
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                if newWidth > 0 { gridWidth = newWidth }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 14)
            .recapBrightCard()
        }
        .task {
            guard animated, !reduceMotion else {
                bubblesRevealed = true
                return
            }
            bubblesRevealed = false
            try? await Task.sleep(for: .milliseconds(280))
            guard !Task.isCancelled else { return }
            bubblesRevealed = true
        }
    }
}

private struct RecapChartCard: View {
    let title: String
    let buckets: [(label: String, seconds: TimeInterval)]
    let barColor: Color
    let animated: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealedBarCount: Int

    init(title: String, buckets: [(label: String, seconds: TimeInterval)], barColor: Color, animated: Bool) {
        self.title = title
        self.buckets = buckets
        self.barColor = barColor
        self.animated = animated
        _revealedBarCount = State(initialValue: animated ? 0 : buckets.count)
    }

    var body: some View {
        let peakSeconds = buckets.lazy.map(\.seconds).max() ?? 0
        let maxHours = max(1.0, peakSeconds / 3600.0)

        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(FoamFont.bold(16, relativeTo: .headline))
                .foregroundStyle(FoamTheme.ink)

            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .trailing) {
                    Text(String(format: "%.0fh", ceil(maxHours)))
                    Spacer()
                    Text(String(format: "%.0fh", ceil(maxHours / 2)))
                    Spacer()
                    Text("0h")
                }
                .font(FoamFont.medium(10, relativeTo: .caption2))
                .foregroundStyle(FoamTheme.ink.opacity(0.45))
                .frame(width: 28, height: 150)

                ZStack(alignment: .bottom) {
                    VStack {
                        Divider().overlay(FoamTheme.ink.opacity(0.08))
                        Spacer()
                        Divider().overlay(FoamTheme.ink.opacity(0.08))
                        Spacer()
                        Divider().overlay(FoamTheme.ink.opacity(0.14))
                    }
                    .frame(height: 150)

                    HStack(alignment: .bottom, spacing: buckets.count > 8 ? 4 : 8) {
                        ForEach(buckets.indices, id: \.self) { index in
                            let bucket = buckets[index]
                            let hours = bucket.seconds / 3600.0
                            let fraction = hours > 0 ? max(0.05, min(1.0, hours / maxHours)) : 0
                            let isPeak = peakSeconds > 0 && bucket.seconds == peakSeconds
                            let barVisible = !animated || reduceMotion || index < revealedBarCount

                            VStack(spacing: 5) {
                                Text(hours >= 1 ? "\(Int(hours.rounded()))h" : (bucket.seconds > 0 ? "\(Int(bucket.seconds / 60))m" : ""))
                                    .font(FoamFont.bold(9.5, relativeTo: .caption2))
                                    .foregroundStyle(isPeak ? barColor : FoamTheme.ink.opacity(0.58))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                                    .opacity(barVisible && bucket.seconds > 0 ? 1 : 0)

                                ZStack(alignment: .bottom) {
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(FoamTheme.ink.opacity(0.04))
                                        .frame(height: 132)

                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: isPeak ? [barColor, barColor.opacity(0.75)] : [barColor.opacity(0.88), barColor.opacity(0.58)],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .frame(height: max(bucket.seconds > 0 ? 6 : 0, 132 * fraction))
                                        .scaleEffect(y: barVisible ? 1 : 0, anchor: .bottom)
                                }
                                .frame(height: 132)
                                .accessibilityValue(recapDuration(bucket.seconds))

                                Text(bucket.label)
                                    .font(FoamFont.bold(buckets.count > 8 ? 9.5 : 11.5, relativeTo: .caption2))
                                    .foregroundStyle(isPeak ? FoamTheme.ink : FoamTheme.ink.opacity(0.68))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
        .padding(16)
        .recapBrightCard()
        .task {
            guard animated, !reduceMotion else {
                revealedBarCount = buckets.count
                return
            }
            revealedBarCount = 0
            try? await Task.sleep(for: .milliseconds(300))
            let stepMs = buckets.count > 8 ? 170 : 280
            for index in 1...max(1, buckets.count) {
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.55, dampingFraction: 0.78)) {
                    revealedBarCount = index
                }
                if index < buckets.count {
                    try? await Task.sleep(for: .milliseconds(stepMs))
                }
            }
        }
    }
}

private struct RecapTimeOfDayCard: View {
    let title: String
    let buckets: [CoupleRecapTimeOfDayBucket]
    let animated: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealedRowCount: Int

    init(title: String, buckets: [CoupleRecapTimeOfDayBucket], animated: Bool) {
        self.title = title
        self.buckets = buckets
        self.animated = animated
        _revealedRowCount = State(initialValue: animated ? 0 : buckets.count)
    }

    private func icon(for id: String) -> String {
        switch id {
        case "morning": "sunrise.fill"
        case "afternoon": "sun.max.fill"
        case "evening": "sunset.fill"
        default: "moon.stars.fill"
        }
    }

    private func tint(for id: String) -> Color {
        switch id {
        case "morning": Color(red: 0.96, green: 0.64, blue: 0.24)
        case "afternoon": Color(red: 0.28, green: 0.62, blue: 0.96)
        case "evening": Color(red: 0.94, green: 0.44, blue: 0.56)
        default: Color(red: 0.52, green: 0.42, blue: 0.88)
        }
    }

    var body: some View {
        let maxSeconds = max(1, buckets.lazy.map(\.totalSeconds).max() ?? 0)

        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(FoamFont.bold(16, relativeTo: .headline))
                .foregroundStyle(FoamTheme.ink)

            ForEach(buckets.indices, id: \.self) { index in
                let bucket = buckets[index]
                let col = tint(for: bucket.id)
                let rowVisible = !animated || reduceMotion || index < revealedRowCount

                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Label(bucket.label, systemImage: icon(for: bucket.id))
                            .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink)
                        Spacer()
                        Text(recapDuration(bucket.totalSeconds))
                            .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink.opacity(0.78))
                            .monospacedDigit()
                            .opacity(rowVisible ? 1 : 0)
                    }
                    GeometryReader { geo in
                        let targetWidth = max(bucket.totalSeconds > 0 ? 10 : 0, geo.size.width * (bucket.totalSeconds / maxSeconds))
                        ZStack(alignment: .leading) {
                            Capsule().fill(FoamTheme.ink.opacity(0.08))
                            Capsule()
                                .fill(col.gradient)
                                .frame(width: rowVisible ? targetWidth : 0)
                        }
                    }
                    .frame(height: 11)
                }
            }
        }
        .padding(16)
        .recapBrightCard()
        .task {
            guard animated, !reduceMotion else {
                revealedRowCount = buckets.count
                return
            }
            revealedRowCount = 0
            try? await Task.sleep(for: .milliseconds(300))
            for index in 1...max(1, buckets.count) {
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.56)) {
                    revealedRowCount = index
                }
                if index < buckets.count {
                    try? await Task.sleep(for: .milliseconds(450))
                }
            }
        }
    }
}

private struct RecapLongestDayCard: View {
    let day: CoupleRecapDayHighlight
    let animated: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let heroID = day.heroPhotoID {
                RecapAnimatedBlock(delay: 0.20, animated: animated) {
                    RecapThumbnail(id: heroID, size: .hero)
                        .frame(maxHeight: 210)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }

            RecapAnimatedBlock(delay: 0.62, animated: animated) {
                HStack {
                    Text(day.dayKey)
                        .font(FoamFont.bold(15, relativeTo: .headline))
                        .foregroundStyle(Color(red: 0.94, green: 0.44, blue: 0.56))
                    Spacer()
                    Text(recapDuration(day.totalSeconds))
                        .font(FoamFont.bold(20, relativeTo: .title3))
                        .foregroundStyle(FoamTheme.ink)
                }
            }

            RecapAnimatedBlock(delay: 1.05, animated: animated) {
                VStack(alignment: .leading, spacing: 6) {
                    if let place = day.placeLabel {
                        Label(place, systemImage: "mappin.circle.fill")
                            .font(FoamFont.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink)
                    }
                    if let memo = day.memoPreview, !memo.isEmpty {
                        Text("「\(memo)」")
                            .font(FoamFont.medium(13.5, relativeTo: .footnote))
                            .foregroundStyle(FoamTheme.ink.opacity(0.76))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(OHText("写真 \(day.photoCount)枚 · 動画 \(day.videoCount)本", "\(day.photoCount) 張照片 · \(day.videoCount) 部影片"))
                        .font(FoamFont.medium(12, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.58))
                }
            }
        }
        .padding(16)
        .recapBrightCard()
    }
}

private struct RecapTopPlacesSummaryStrip: View {
    let places: [CoupleRecapPlaceSpot]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(places.prefix(3)) { spot in
                HStack(spacing: 4) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color(red: 0.94, green: 0.44, blue: 0.56))
                    Text(spot.title)
                        .font(FoamFont.bold(11.5, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink)
                        .lineLimit(1)
                    Text(OHText("\(spot.visitCount)回", "\(spot.visitCount) 次"))
                        .font(FoamFont.medium(10.5, relativeTo: .caption2))
                        .foregroundStyle(FoamTheme.ink.opacity(0.58))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.88), in: Capsule())
                .overlay { Capsule().strokeBorder(Color.white, lineWidth: 1) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RecapMemoriesCard: View {
    let report: CoupleRecapReport
    let partnerName: String?
    let animated: Bool

    var body: some View {
        let planLabel = partnerName.map { OHText("\($0)と過ごした予定", "和\($0)一起參加的行程") } ?? OHText("ふたりで過ごした予定", "兩人一起參加的行程")
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                RecapAnimatedBlock(delay: 0.18, animated: animated) {
                    countTile(OHText("写真", "照片"), OHText("\(report.photoCount)枚", "\(report.photoCount) 張"), icon: "photo.on.rectangle", tint: Color(red: 0.94, green: 0.44, blue: 0.56))
                }
                RecapAnimatedBlock(delay: 0.36, animated: animated) {
                    countTile(OHText("動画", "影片"), OHText("\(report.videoCount)本", "\(report.videoCount) 部"), icon: "video.fill", tint: Color(red: 0.28, green: 0.58, blue: 0.94))
                }
                RecapAnimatedBlock(delay: 0.54, animated: animated) {
                    countTile(OHText("メモ", "筆記"), OHText("\(report.memoCount)件", "\(report.memoCount) 則"), icon: "note.text", tint: Color(red: 0.88, green: 0.58, blue: 0.16))
                }
                RecapAnimatedBlock(delay: 0.72, animated: animated) {
                    countTile(OHText("叶えた願い", "已實現的願望"), OHText("\(report.completedWishCount)件", "\(report.completedWishCount) 個"), icon: "heart.fill", tint: Color(red: 0.56, green: 0.44, blue: 0.92))
                }
                RecapAnimatedBlock(delay: 0.90, animated: animated) {
                    countTile(planLabel, OHText("\(report.completedPlanCount)件", "\(report.completedPlanCount) 項"), icon: "calendar.badge.checkmark", tint: Color(red: 0.18, green: 0.70, blue: 0.56))
                }
            }

            if !report.completedWishTitles.isEmpty {
                RecapAnimatedBlock(delay: 1.18, animated: animated) {
                    titleList(OHText("叶えた願い", "已實現的願望"), items: report.completedWishTitles, icon: "heart.circle.fill", tint: Color(red: 0.94, green: 0.44, blue: 0.56))
                }
            }
            if !report.planTitles.isEmpty {
                RecapAnimatedBlock(delay: 1.42, animated: animated) {
                    titleList(planLabel, items: report.planTitles, icon: "sparkles", tint: Color(red: 0.18, green: 0.70, blue: 0.56))
                }
            }
        }
    }

    private func countTile(_ title: String, _ value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(FoamFont.bold(11.5, relativeTo: .caption))
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .font(FoamFont.bold(20, relativeTo: .title3))
                .foregroundStyle(FoamTheme.ink)
        }
        .padding(13)
        .recapBrightCard()
    }

    private func titleList(_ title: String, items: [String], icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(FoamFont.bold(15, relativeTo: .headline))
                .foregroundStyle(FoamTheme.ink)
            ForEach(items.indices, id: \.self) { index in
                Label(items[index], systemImage: icon)
                    .font(FoamFont.medium(13.5, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink.opacity(0.86))
                    .tint(tint)
            }
        }
        .padding(15)
        .recapBrightCard()
    }
}

private struct CoupleRecapSharePosterView: View {
    let report: CoupleRecapReport
    let backgroundImage: UIImage?
    let timeTogetherTitle: String

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let backgroundImage {
                Image(uiImage: backgroundImage)
                    .resizable()
                    .scaledToFill()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 360, maxHeight: 390)
                    .clipped()
                    .overlay {
                        LinearGradient(
                            colors: [.black.opacity(0.32), .clear, .black.opacity(0.68)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
            } else {
                LinearGradient(
                    colors: [
                        Color(red: 0.85, green: 0.92, blue: 1.00),
                        Color(red: 0.99, green: 0.91, blue: 0.96),
                        Color(red: 1.00, green: 0.95, blue: 0.88)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(height: 360)
            }

            let lightText = backgroundImage != nil
            let fg: Color = lightText ? .white : FoamTheme.ink
            let subFg: Color = lightText ? .white.opacity(0.84) : FoamTheme.ink.opacity(0.72)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(report.period.title)
                        .font(FoamFont.bold(16, relativeTo: .headline))
                    Spacer()
                    Text("OurHours")
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(lightText ? .white.opacity(0.22) : .white.opacity(0.85), in: Capsule())
                }
                .foregroundStyle(fg)

                Spacer(minLength: 40)

                VStack(alignment: .leading, spacing: 6) {
                    Text(timeTogetherTitle)
                        .font(FoamFont.bold(13, relativeTo: .caption))
                        .foregroundStyle(subFg)

                    Text(recapDuration(report.totalSeconds))
                        .font(FoamFont.bold(34, relativeTo: .largeTitle))
                        .foregroundStyle(fg)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)

                    Text(OHText("会えた日 \(report.metDays)日 · 写真 \(report.photoCount)枚", "見面 \(report.metDays) 天 · \(report.photoCount) 張照片"))
                        .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                        .foregroundStyle(subFg)

                    if let topSpot = report.topPlaces.first {
                        Label(topSpot.title, systemImage: "mappin.and.ellipse")
                            .font(FoamFont.bold(13, relativeTo: .caption))
                            .foregroundStyle(subFg)
                            .lineLimit(1)
                    }
                }
            }
            .padding(22)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 375)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Color.white.opacity(backgroundImage != nil ? 0.35 : 0.95), lineWidth: 1.5)
        }
        .shadow(color: FoamTheme.ink.opacity(0.12), radius: 14, y: 6)
    }
}

private struct RecapDayHighlightRow: View {
    let day: CoupleRecapDayHighlight

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let id = day.heroPhotoID {
                RecapThumbnail(id: id)
                    .frame(width: 72, height: 72)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(day.dayKey)
                        .font(FoamFont.bold(14.5, relativeTo: .subheadline))
                        .foregroundStyle(Color(red: 0.94, green: 0.44, blue: 0.56))
                    Spacer()
                    Text(recapDuration(day.totalSeconds))
                        .font(FoamFont.bold(14, relativeTo: .subheadline))
                        .foregroundStyle(FoamTheme.ink)
                }
                if let place = day.placeLabel {
                    Label(place, systemImage: "mappin")
                        .font(FoamFont.medium(12.5, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.75))
                }
                Text(OHText("写真 \(day.photoCount)枚 · 動画 \(day.videoCount)本", "\(day.photoCount) 張照片 · \(day.videoCount) 部影片"))
                    .font(FoamFont.medium(12, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink.opacity(0.56))
                if let memo = day.memoPreview, !memo.isEmpty {
                    Text(memo)
                        .font(FoamFont.medium(12.5, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.84))
                        .lineLimit(3)
                }
            }
        }
    }
}

private struct RecapPosterKey: Equatable {
    let period: CoupleRecapPeriod
    let totalSeconds: TimeInterval
    let metDays: Int
    let photoCount: Int
    let topPlace: String?
    let heading: String
    let photo: RecapPhotoRequest?
}

private struct RecapPoster {
    let key: RecapPosterKey
    let background: UIImage?
    let shareImage: Image
}

private enum RecapPhotoSize: Int, Sendable {
    case tile = 480
    case hero = 1020
    case poster = 1125 // 375 pt × export scale 3
}

private struct RecapPhotoRequest: Equatable, Sendable {
    let id: UUID
    let thumbnailID: UUID?
    let revision: Int
    let size: RecapPhotoSize

    @MainActor func load(from model: AppModel) async -> UIImage? {
        let primaryID = size == .poster ? id : thumbnailID ?? id
        if let image = await model.dayThumbnailImage(id: primaryID, maxPixelSize: size.rawValue) { return image }
        let fallbackID = size == .poster ? thumbnailID : id
        guard !Task.isCancelled, let fallbackID, fallbackID != primaryID else { return nil }
        return await model.dayThumbnailImage(id: fallbackID, maxPixelSize: size.rawValue)
    }
}

private struct RecapThumbnail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.recapThumbnailIDs) private var thumbnailIDs
    @State private var loaded: (request: RecapPhotoRequest, image: UIImage)?
    let id: UUID
    var size: RecapPhotoSize = .tile

    var body: some View {
        let request = RecapPhotoRequest(id: id, thumbnailID: thumbnailIDs[id], revision: model.assetRevision, size: size)
        Rectangle()
            .fill(FoamTheme.ink.opacity(0.06))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let loaded, loaded.request == request {
                    Image(uiImage: loaded.image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(FoamTheme.ink.opacity(0.35))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityLabel(OHText("思い出の写真", "回憶照片"))
            .task(id: request) {
                guard loaded?.request != request else { return }
                let image = await request.load(from: model)
                guard !Task.isCancelled else { return }
                loaded = image.map { (request, $0) }
            }
    }
}

// MARK: - Helpers

private func recapDuration(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds / 60)
    return OHText("\(minutes / 60)時間\(minutes % 60)分", "\(minutes / 60) 小時 \(minutes % 60) 分鐘")
}

private extension View {
    func recapBrightCard() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: 1.2)
            }
            .shadow(color: FoamTheme.ink.opacity(0.07), radius: 12, y: 4)
    }
}

private struct RecapPastelSky: View {
    let slide: RecapSlideKind

    private var colors: [Color] {
        switch slide {
        case .intro, .totalTimeReveal, .finale:
            [Color(red: 0.91, green: 0.95, blue: 1.00), Color(red: 1.00, green: 0.94, blue: 0.96), Color(red: 1.00, green: 0.97, blue: 0.91)]
        case .calendarOrYear:
            [Color(red: 0.92, green: 0.98, blue: 0.95), Color(red: 0.94, green: 0.96, blue: 1.00)]
        case .weekdayRhythm, .timeOfDayRhythm:
            [Color(red: 0.90, green: 0.96, blue: 1.00), Color(red: 0.95, green: 0.93, blue: 1.00)]
        case .longestDay, .bestShot:
            [Color(red: 1.00, green: 0.95, blue: 0.91), Color(red: 1.00, green: 0.92, blue: 0.95)]
        case .places:
            [Color(red: 0.91, green: 0.97, blue: 0.96), Color(red: 0.93, green: 0.95, blue: 1.00)]
        case .memories:
            [Color(red: 0.99, green: 0.94, blue: 0.98), Color(red: 1.00, green: 0.97, blue: 0.92)]
        }
    }

    var body: some View {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
