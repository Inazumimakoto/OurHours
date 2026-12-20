import OurHoursCore
import SwiftUI

enum CustomizerMode: String, CaseIterable, Identifiable {
    case bubble
    case homeDecor

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .bubble: OHText("シャボン玉", "泡泡")
        case .homeDecor: OHText("ホーム飾り", "首頁裝飾")
        }
    }

    var symbolName: String {
        switch self {
        case .bubble: "sparkles"
        case .homeDecor: "wand.and.stars"
        }
    }
}

struct BubbleCustomizerView: View {
    var initialMode: CustomizerMode = .bubble
    var initialCategory: BubbleCustomizationCategory = .color
    var initialHomeDecorCategory: HomeDecorSlotCategory = .aura

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var mode: CustomizerMode
    @State private var selectedCategory: BubbleCustomizationCategory
    @State private var selectedHomeDecorCategory: HomeDecorSlotCategory
    @State private var isExpressionRotationMode = false
    @State private var previewBounce = 0
    @State private var lockedHintMessage: String?
    @State private var paywallTrigger: PlusPaywallTrigger?
    @State private var cachedBubbleProgress: BubbleUnlockProgress?
    @State private var cachedHomeDecorProgress: HomeDecorUnlockProgress?

    init(
        initialMode: CustomizerMode = .bubble,
        initialCategory: BubbleCustomizationCategory = .color,
        initialHomeDecorCategory: HomeDecorSlotCategory = .aura
    ) {
        self.initialMode = initialMode
        self.initialCategory = initialCategory
        self.initialHomeDecorCategory = initialHomeDecorCategory
        _mode = State(initialValue: initialMode)
        _selectedCategory = State(initialValue: initialCategory)
        _selectedHomeDecorCategory = State(initialValue: initialHomeDecorCategory)
    }

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    private var isPaired: Bool {
        model.snapshot.isPaired
    }

    var body: some View {
        let progress = cachedBubbleProgress ?? model.bubbleUnlockProgress()
        let homeDecorProgress = cachedHomeDecorProgress ?? model.homeDecorUnlockProgress()

        ZStack {
            FoamTheme.sky(together: model.isTogetherNow)
                .ignoresSafeArea()

            VStack(spacing: 10) {
                headerBar
                    .padding(.horizontal, 18)
                    .padding(.top, 12)

                modeSwitcher
                    .padding(.horizontal, 18)

                if mode == .bubble {
                    bubbleCustomizerBody(progress: progress)
                } else {
                    homeDecorCustomizerBody(progress: homeDecorProgress)
                }
            }
        }
        .font(FoamFont.medium(16))
        .foregroundStyle(FoamTheme.ink)
        .preferredColorScheme(.light)
        .onAppear {
            if cachedBubbleProgress == nil {
                cachedBubbleProgress = model.bubbleUnlockProgress()
            }
            if cachedHomeDecorProgress == nil {
                cachedHomeDecorProgress = model.homeDecorUnlockProgress()
            }
            isExpressionRotationMode = !model.localBubbleExpressionRotation.isEmpty
        }
        .onChange(of: model.isPlusActive) { _, _ in
            cachedBubbleProgress = model.bubbleUnlockProgress()
            cachedHomeDecorProgress = model.homeDecorUnlockProgress()
        }
        .onChange(of: model.snapshot.isPaired) { _, _ in
            cachedBubbleProgress = model.bubbleUnlockProgress()
            cachedHomeDecorProgress = model.homeDecorUnlockProgress()
        }
        .onChange(of: model.unseenUnlockedItemIDs) { _, _ in
            cachedBubbleProgress = model.bubbleUnlockProgress()
            cachedHomeDecorProgress = model.homeDecorUnlockProgress()
        }
        .onChange(of: model.unseenUnlockedHomeDecorIDs) { _, _ in
            cachedBubbleProgress = model.bubbleUnlockProgress()
            cachedHomeDecorProgress = model.homeDecorUnlockProgress()
        }
        .onChange(of: mode) { _, _ in
            lockedHintMessage = nil
        }
        .onChange(of: selectedCategory) { _, _ in
            lockedHintMessage = nil
        }
        .onChange(of: selectedHomeDecorCategory) { _, _ in
            lockedHintMessage = nil
        }
        .onDisappear {
            model.markBubbleUnlocksSeen()
            model.markHomeDecorUnlocksSeen()
        }
        .plusPaywallCover(item: $paywallTrigger)
    }

    private var headerBar: some View {
        ZStack {
            Text(mode == .bubble ? OHText("シャボン玉きせかえ", "泡泡換裝") : OHText("ホーム飾り", "首頁裝飾"))
                .font(FoamFont.bold(20, relativeTo: .title3))
                .foregroundStyle(FoamTheme.ink)
            HStack {
                Spacer()
                FoamRoundIconButton(size: 40, accessibilityLabel: OHText("閉じる", "關閉")) {
                    dismiss()
                } icon: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(FoamTheme.ink.opacity(0.82))
                }
            }
        }
    }

    private var modeSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(CustomizerMode.allCases) { item in
                let active = mode == item
                let hasNew = item == .bubble
                    ? !model.unseenUnlockedItemIDs.isEmpty
                    : !model.unseenUnlockedHomeDecorIDs.isEmpty
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                        mode = item
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.symbolName)
                            .font(.system(size: 11.5, weight: .bold))
                        Text(item.displayName)
                            .font(FoamFont.bold(13, relativeTo: .subheadline))
                        if hasNew {
                            Circle()
                                .fill(FoamTheme.warmAccent)
                                .frame(width: 6, height: 6)
                        }
                    }
                    .foregroundStyle(active ? .white : FoamTheme.ink.opacity(0.76))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(active ? FoamTheme.ink : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.white.opacity(0.58), in: Capsule())
    }

    @ViewBuilder
    private func bubbleCustomizerBody(progress: BubbleUnlockProgress) -> some View {
        let totalRewards = BubbleUnlockCatalog.nonStarterItems.count
        let unlockedRewards = progress.unlockedNonStarterItems.count

        previewStage(progress: progress, unlockedRewards: unlockedRewards, totalRewards: totalRewards)
            .padding(.horizontal, 18)

        if let lockedHintMessage {
            lockedHintBanner(lockedHintMessage)
        }

        categoryStrip

        if selectedCategory == .expression {
            expressionRotationControls
                .padding(.horizontal, 18)
        } else if selectedCategory == .mole {
            HStack(spacing: 5) {
                Image(systemName: "hand.tap.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(FoamTheme.warmAccent)
                Text(OHText("ほくろは複数まとめて付けられます（\(model.localBubbleDecorations.moles.count)個選択中）", "可以同時加上多顆痣（已選 \(model.localBubbleDecorations.moles.count) 顆）"))
                    .font(FoamFont.bold(11.5, relativeTo: .caption))
                    .foregroundStyle(FoamTheme.ink.opacity(0.78))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
        }

        ScrollView {
            LazyVGrid(columns: gridColumns, spacing: 10) {
                ForEach(BubbleUnlockCatalog.items(in: selectedCategory)) { item in
                    itemCard(item: item, progress: progress)
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
    }

    @ViewBuilder
    private func lockedHintBanner(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(FoamTheme.warmAccent)
            Text(message)
                .font(FoamFont.bold(12, relativeTo: .caption))
                .foregroundStyle(FoamTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.84), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 18)
        .transition(.opacity)
    }

    private func previewStage(
        progress: BubbleUnlockProgress,
        unlockedRewards: Int,
        totalRewards: Int
    ) -> some View {
        VStack(spacing: 10) {
            Button {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                if !reduceMotion {
                    previewBounce += 1
                }
            } label: {
                MascotBubbleAvatar(
                    color: model.localBubbleColor,
                    expression: model.localBubbleExpression,
                    expressionRotationPool: model.localBubbleExpressionRotation,
                    isFastPreviewRotation: true,
                    decorations: model.localBubbleDecorations,
                    size: 136,
                    animated: !reduceMotion,
                    isTogether: model.isTogetherNow
                )
                .keyframeAnimator(initialValue: CGFloat(1), trigger: previewBounce) { content, scale in
                    content.scaleEffect(x: 2 - scale, y: scale)
                } keyframes: { _ in
                    SpringKeyframe(0.86, duration: 0.12)
                    SpringKeyframe(1, duration: 0.42, spring: .bouncy)
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(OHText("シャボン玉のプレビュー", "預覽泡泡"))

            HStack(spacing: 8) {
                progressChip(
                    icon: "clock.fill",
                    text: OHText("累計 \(FoamTheme.duration(progress.cumulativeSeconds)) / 1,095時間", "\(Int(progress.cumulativeSeconds / 3600))/1,095 小時")
                )
                progressChip(
                    icon: "calendar",
                    text: OHText("\(progress.effectiveDays)日目 / 365日", "\(progress.effectiveDays)/365 天")
                )
                progressChip(
                    icon: "sparkles",
                    text: OHText("解放 \(unlockedRewards)/\(totalRewards)", "已解鎖 \(unlockedRewards)/\(totalRewards)")
                )
            }
            .lineLimit(1)
            .minimumScaleFactor(0.72)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(26),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 3.7,
                wobbleScale: 0.35,
                animated: false
            )
        }
    }

    private func progressChip(icon: String, text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(FoamTheme.warmAccent)
            Text(text)
                .font(FoamFont.bold(11, relativeTo: .caption2))
                .foregroundStyle(FoamTheme.ink.opacity(0.84))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.72), in: Capsule())
    }

    private var expressionRotationControls: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.8)) {
                        isExpressionRotationMode = false
                        model.setLocalBubbleExpressionRotation([])
                    }
                } label: {
                    Text(OHText("1つに固定", "固定一種"))
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(!isExpressionRotationMode ? .white : FoamTheme.ink.opacity(0.78))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(!isExpressionRotationMode ? FoamTheme.ink : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.8)) {
                        isExpressionRotationMode = true
                        if model.localBubbleExpressionRotation.isEmpty {
                            model.setLocalBubbleExpressionRotation([model.localBubbleExpression])
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 10.5, weight: .bold))
                        Text(OHText("ランダムローテ", "隨機輪替"))
                            .font(FoamFont.bold(12, relativeTo: .caption))
                    }
                    .foregroundStyle(isExpressionRotationMode ? .white : FoamTheme.ink.opacity(0.78))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(isExpressionRotationMode ? FoamTheme.ink : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(3)
            .background(Color.white.opacity(0.60), in: Capsule())

            if isExpressionRotationMode {
                let count = model.localBubbleExpressionRotation.count
                let hint = count >= 2
                    ? OHText("選んだ \(count) 個の表情がランダムな間隔で切り替わります", "選取的 \(count) 種表情會不定時隨機切換")
                    : OHText("あと \(max(1, 2 - count)) 個以上選ぶとローテーションが始まります", "再選至少 \(max(1, 2 - count)) 種表情就會開始輪替")
                Text(hint)
                    .font(FoamFont.bold(11, relativeTo: .caption2))
                    .foregroundStyle(count >= 2 ? FoamTheme.warmAccent : FoamTheme.ink.opacity(0.70))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var categoryStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(BubbleCustomizationCategory.allCases) { category in
                        let selected = selectedCategory == category
                        let hasNew = categoryHasUnseenItems(category)
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                                selectedCategory = category
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: category.symbolName)
                                    .font(.system(size: 11, weight: .bold))
                                Text(category.displayName)
                                    .font(FoamFont.bold(12, relativeTo: .caption))
                                if hasNew {
                                    Circle()
                                        .fill(FoamTheme.warmAccent)
                                        .frame(width: 6, height: 6)
                                }
                            }
                            .foregroundStyle(selected ? .white : FoamTheme.ink.opacity(0.82))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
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
                        .id(category)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 2)
            }
            .onAppear {
                proxy.scrollTo(selectedCategory, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private func itemCard(item: BubbleUnlockItem, progress: BubbleUnlockProgress) -> some View {
        let unlocked = progress.isUnlocked(item)
        let selected = isItemSelected(item)
        let isPlusLocked = !unlocked && item.requirement.isPlus
        let isNew = unlocked && !item.requirement.isPlus && model.unseenUnlockedItemIDs.contains(item.id)
        let displayTitle = (!unlocked && item.requirement.isSecret) ? "？？？" : item.title

        Button {
            if unlocked {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                lockedHintMessage = nil
                applyItem(item)
            } else if item.requirement.isPlus {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                lockedHintMessage = nil
                paywallTrigger = .customization
            } else {
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                let rem = progress.remainingText(for: item.requirement) ?? ""
                if item.requirement.isSecret || item.requirement.isEvent || item.requirement.isMission {
                    lockedHintMessage = rem
                } else {
                    lockedHintMessage = OHText("「\(item.title)」は \(item.requirement.requirementLabel) で解放（\(rem)）", "達成「\(item.requirement.requirementLabel)」即可解鎖「\(item.title)」（\(rem)）")
                }
            }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if isPlusLocked {
                        Circle()
                            .fill(Color(red: 0.86, green: 0.90, blue: 0.98))
                            .frame(width: 50, height: 50)
                        miniPreview(for: item)
                            .saturation(0)
                            .opacity(0.28)
                            .drawingGroup()
                    } else {
                        miniPreview(for: item)
                            .drawingGroup()
                            .opacity(unlocked ? 1.0 : 0.28)
                            .saturation(unlocked ? 1.0 : 0.35)
                    }

                    if !unlocked {
                        let lockSymbol = if item.requirement.isPlus {
                            "lock.fill"
                        } else if item.requirement.isSecret {
                            "questionmark.circle.fill"
                        } else if item.requirement.isEvent {
                            "sparkles"
                        } else if item.requirement.isMission {
                            "trophy.fill"
                        } else {
                            "lock.fill"
                        }
                        Image(systemName: lockSymbol)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(isPlusLocked ? Color(red: 0.20, green: 0.36, blue: 0.78) : FoamTheme.ink.opacity(0.82))
                            .padding(6)
                            .background(Color.white.opacity(0.92), in: Circle())
                            .shadow(color: .black.opacity(isPlusLocked ? 0.12 : 0), radius: 3, y: 1)
                    }
                }
                .frame(height: 62)

                Text(displayTitle)
                    .font(FoamFont.bold(11.5, relativeTo: .caption))
                    .foregroundStyle(unlocked ? FoamTheme.ink : FoamTheme.ink.opacity(0.60))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if unlocked {
                    let activeStatusText: String = {
                        if selected {
                            if case .expression = item.payload, isExpressionRotationMode {
                                return OHText("ローテ中", "輪替中")
                            }
                            return OHText("着用中", "使用中")
                        }
                        return item.requirement == .starter ? OHText("きほん", "基本款") : item.requirement.requirementLabel
                    }()
                    Text(activeStatusText)
                        .font(FoamFont.medium(10, relativeTo: .caption2))
                        .foregroundStyle(selected ? FoamTheme.warmAccent : FoamTheme.ink.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else if item.requirement.isPlus {
                    Text(item.requirement.requirementLabel)
                        .font(FoamFont.bold(9.5, relativeTo: .caption2))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.22, green: 0.56, blue: 0.96),
                                    Color(red: 0.62, green: 0.40, blue: 0.96)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: Capsule()
                        )
                } else if item.requirement.isEvent {
                    Text(item.requirement.requirementLabel)
                        .font(FoamFont.bold(9.5, relativeTo: .caption2))
                        .foregroundStyle(FoamTheme.warmAccent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                } else {
                    VStack(spacing: 3) {
                        Text(item.requirement.requirementLabel)
                            .font(FoamFont.bold(9.5, relativeTo: .caption2))
                            .foregroundStyle(FoamTheme.warmAccent)
                            .lineLimit(1)

                        GeometryReader { geo in
                            let fraction = progress.progressFraction(for: item.requirement)
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(FoamTheme.ink.opacity(0.10))
                                Capsule()
                                    .fill(FoamTheme.warmAccent.opacity(0.82))
                                    .frame(width: max(0, geo.size.width * fraction))
                            }
                        }
                        .frame(height: 4)
                        .padding(.horizontal, 6)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 118)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(selected ? Color.white.opacity(0.94) : Color.white.opacity(unlocked ? 0.72 : 0.45))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        selected ? FoamTheme.warmAccent : Color.white.opacity(unlocked ? 0.9 : 0.55),
                        lineWidth: selected ? 2.2 : 1
                    )
            }
            .overlay(alignment: .topTrailing) {
                if isNew {
                    Text(OHText("NEW", "新"))
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(FoamTheme.warmAccent, in: Capsule())
                        .padding(5)
                } else if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(FoamTheme.warmAccent, .white)
                        .padding(5)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(OHText("\(displayTitle)\(selected ? "、選択中" : "")\(unlocked ? "" : "、ロック中")", "\(displayTitle)\(selected ? "，已選取" : "")\(unlocked ? "" : "，尚未解鎖")"))
    }

    @ViewBuilder
    private func miniPreview(for item: BubbleUnlockItem) -> some View {
        switch item.payload {
        case let .color(color):
            MascotBubbleAvatar(
                color: color,
                expression: model.localBubbleExpression == .classic ? .smile : model.localBubbleExpression,
                decorations: .none,
                size: 50,
                animated: false
            )
        case let .expression(expr):
            MascotBubbleAvatar(
                color: model.localBubbleColor,
                expression: expr,
                decorations: .none,
                size: 50,
                animated: false
            )
        case let .ears(ears):
            MascotBubbleAvatar(
                color: model.localBubbleColor,
                expression: .smile,
                decorations: BubbleDecorationLoadout(ears: ears),
                size: 46,
                animated: false
            )
        case let .headwear(headwear):
            MascotBubbleAvatar(
                color: model.localBubbleColor,
                expression: .smile,
                decorations: BubbleDecorationLoadout(headwear: headwear),
                size: 46,
                animated: false
            )
        case let .outfit(outfit):
            MascotBubbleAvatar(
                color: model.localBubbleColor,
                expression: .smile,
                decorations: BubbleDecorationLoadout(outfit: outfit),
                size: 46,
                animated: false
            )
        case let .eyebrows(brows):
            MascotBubbleAvatar(
                color: model.localBubbleColor,
                expression: .smile,
                decorations: BubbleDecorationLoadout(eyebrows: brows),
                size: 50,
                animated: false
            )
        case let .facialHair(hair):
            MascotBubbleAvatar(
                color: model.localBubbleColor,
                expression: .smile,
                decorations: BubbleDecorationLoadout(facialHair: hair),
                size: 50,
                animated: false
            )
        case let .eyewear(glasses):
            MascotBubbleAvatar(
                color: model.localBubbleColor,
                expression: .smile,
                decorations: BubbleDecorationLoadout(eyewear: glasses),
                size: 50,
                animated: false
            )
        case let .mole(mole):
            MascotBubbleAvatar(
                color: model.localBubbleColor,
                expression: .smile,
                decorations: BubbleDecorationLoadout(moles: mole == .none ? [] : [mole]),
                size: 50,
                animated: false
            )
        case let .makeup(makeup):
            MascotBubbleAvatar(
                color: model.localBubbleColor,
                expression: .smile,
                decorations: BubbleDecorationLoadout(makeup: makeup),
                size: 50,
                animated: false
            )
        }
    }

    private func categoryHasUnseenItems(_ category: BubbleCustomizationCategory) -> Bool {
        guard !model.unseenUnlockedItemIDs.isEmpty else { return false }
        return BubbleUnlockCatalog.items(in: category).contains { model.unseenUnlockedItemIDs.contains($0.id) }
    }

    private func isItemSelected(_ item: BubbleUnlockItem) -> Bool {
        switch item.payload {
        case let .color(color):
            return model.localBubbleColor == color
        case let .expression(expr):
            if isExpressionRotationMode {
                return model.localBubbleExpressionRotation.contains(expr)
            }
            return model.localBubbleExpression == expr
        case let .ears(ears):
            return model.localBubbleDecorations.ears == ears
        case let .headwear(headwear):
            return model.localBubbleDecorations.headwear == headwear
        case let .outfit(outfit):
            return model.localBubbleDecorations.outfit == outfit
        case let .eyebrows(brows):
            return model.localBubbleDecorations.eyebrows == brows
        case let .facialHair(hair):
            return model.localBubbleDecorations.facialHair == hair
        case let .eyewear(glasses):
            return model.localBubbleDecorations.eyewear == glasses
        case let .mole(mole):
            if mole == .none {
                return model.localBubbleDecorations.moles.isEmpty
            }
            return model.localBubbleDecorations.moles.contains(mole)
        case let .makeup(makeup):
            return model.localBubbleDecorations.makeup == makeup
        }
    }

    private func applyItem(_ item: BubbleUnlockItem) {
        if case let .expression(expr) = item.payload {
            if isExpressionRotationMode {
                var pool = model.localBubbleExpressionRotation
                if let idx = pool.firstIndex(of: expr) {
                    if pool.count > 1 {
                        pool.remove(at: idx)
                    }
                } else {
                    pool.append(expr)
                }
                model.setLocalBubbleExpressionRotation(pool)
                return
            } else {
                model.setLocalBubbleExpressionRotation([])
            }
        }

        var decorations = model.localBubbleDecorations
        switch item.payload {
        case let .color(color):
            model.setLocalBubbleColor(color)
        case let .expression(expr):
            model.setLocalBubbleExpression(expr)
        case let .ears(ears):
            decorations.ears = ears
            model.setLocalBubbleDecorations(decorations)
        case let .headwear(headwear):
            decorations.headwear = headwear
            model.setLocalBubbleDecorations(decorations)
        case let .outfit(outfit):
            decorations.outfit = outfit
            model.setLocalBubbleDecorations(decorations)
        case let .eyebrows(brows):
            decorations.eyebrows = brows
            model.setLocalBubbleDecorations(decorations)
        case let .facialHair(hair):
            decorations.facialHair = hair
            model.setLocalBubbleDecorations(decorations)
        case let .eyewear(glasses):
            decorations.eyewear = glasses
            model.setLocalBubbleDecorations(decorations)
        case let .mole(mole):
            decorations.toggleMole(mole)
            model.setLocalBubbleDecorations(decorations)
        case let .makeup(makeup):
            decorations.makeup = makeup
            model.setLocalBubbleDecorations(decorations)
        }
    }

    // MARK: - Home Decor Mode

    @ViewBuilder
    private func homeDecorCustomizerBody(progress: HomeDecorUnlockProgress) -> some View {
        let loadout = model.homeDecorLoadout
        let unlockedCount = progress.unlockedNonStarterItems.count
        let totalCount = HomeDecorCatalog.nonStarterItems.count

        homeDecorPreviewStage(loadout: loadout, progress: progress, unlockedCount: unlockedCount, totalCount: totalCount)
            .padding(.horizontal, 18)

        if let lockedHintMessage {
            lockedHintBanner(lockedHintMessage)
        }

        homeDecorCategoryStrip

        ScrollView {
            if selectedHomeDecorCategory == .titleBadge {
                titleBadgePickerContent(loadout: loadout, progress: progress)
                    .padding(.horizontal, 18)
                    .padding(.top, 4)
                    .padding(.bottom, 28)
            } else {
                LazyVGrid(columns: gridColumns, spacing: 10) {
                    ForEach(HomeDecorCatalog.items(in: selectedHomeDecorCategory)) { item in
                        homeDecorGridCard(item: item, loadout: loadout, progress: progress)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
        }
    }

    private func homeDecorPreviewStage(
        loadout: HomeDecorLoadout,
        progress: HomeDecorUnlockProgress,
        unlockedCount: Int,
        totalCount: Int
    ) -> some View {
        VStack(spacing: 8) {
            ZStack {
                FoamTheme.sky(together: model.isTogetherNow)

                HomeParticleDecorView(
                    decor: loadout.particle,
                    isTogether: model.isTogetherNow,
                    compact: true
                )

                VStack {
                    HomeSkyMotifDecorView(
                        decor: loadout.skyMotif,
                        isTogether: model.isTogetherNow,
                        compact: true
                    )
                    .frame(height: 62)
                    Spacer(minLength: 0)
                }

                ZStack {
                    HomeAuraDecorView(
                        decor: loadout.aura,
                        isTogether: model.isTogetherNow,
                        compact: true
                    )
                    .frame(width: 148, height: 112)

                    if isPaired {
                        HStack(spacing: -8) {
                            MascotBubbleAvatar(
                                color: model.localBubbleColor,
                                expression: .smile,
                                decorations: model.localBubbleDecorations,
                                size: 46,
                                animated: false
                            )
                            MascotBubbleAvatar(
                                color: model.partnerBubbleColor,
                                expression: model.partnerBubbleExpression,
                                expressionRotationPool: model.partnerBubbleExpressionRotation,
                                decorations: model.partnerBubbleDecorations,
                                size: 46,
                                animated: false
                            )
                        }
                    } else {
                        MascotBubbleAvatar(
                            color: model.localBubbleColor,
                            expression: .smile,
                            decorations: model.localBubbleDecorations,
                            size: 52,
                            animated: false
                        )
                    }
                }
                .offset(y: 4)

                VStack {
                    Spacer()
                    if !loadout.titleBadge.isNone {
                        HomeTitleBadgeView(
                            badge: loadout.titleBadge,
                            isTogether: model.isTogetherNow,
                            compact: true
                        )
                        .padding(.bottom, 8)
                    }
                }
            }
            .frame(height: 168)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.9), lineWidth: 1.2)
            }

            HStack(spacing: 6) {
                Text(OHText("組み合わせ自由（\(loadout.activeSlotCount)/4装着中）· この端末のみ反映", "自由搭配（已使用 \(loadout.activeSlotCount)/4）· 僅套用於此裝置"))
                    .font(FoamFont.medium(11, relativeTo: .caption2))
                    .foregroundStyle(FoamTheme.ink.opacity(0.70))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Spacer(minLength: 4)

                if !loadout.isEmpty {
                    Button(OHText("すべて外す", "全部移除")) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        model.resetHomeDecorLoadout()
                    }
                    .font(FoamFont.bold(11, relativeTo: .caption2))
                    .foregroundStyle(FoamTheme.warmAccent)
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                progressChip(
                    icon: "trophy.fill",
                    text: OHText("達成ミッション \(progress.completedMissionIDs.count)/\(PairMissionCatalog.all.count)", "已完成任務 \(progress.completedMissionIDs.count)/\(PairMissionCatalog.all.count)")
                )
                if let rank = progress.currentMilestoneRank {
                    progressChip(icon: rank.symbolName, text: rank.title)
                }
                progressChip(
                    icon: "wand.and.stars",
                    text: OHText("解放 \(unlockedCount)/\(totalCount)", "已解鎖 \(unlockedCount)/\(totalCount)")
                )
            }
            .lineLimit(1)
            .minimumScaleFactor(0.72)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(26),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 5.3,
                wobbleScale: 0.35,
                animated: false
            )
        }
    }

    private var homeDecorCategoryStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(HomeDecorSlotCategory.allCases) { category in
                        let selected = selectedHomeDecorCategory == category
                        let hasNew = homeDecorCategoryHasUnseenItems(category)
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.78)) {
                                selectedHomeDecorCategory = category
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: category.symbolName)
                                    .font(.system(size: 11, weight: .bold))
                                Text(category.displayName)
                                    .font(FoamFont.bold(12, relativeTo: .caption))
                                if hasNew {
                                    Circle()
                                        .fill(FoamTheme.warmAccent)
                                        .frame(width: 6, height: 6)
                                }
                            }
                            .foregroundStyle(selected ? .white : FoamTheme.ink.opacity(0.82))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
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
                        .id(category)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 2)
            }
            .onAppear {
                proxy.scrollTo(selectedHomeDecorCategory, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private func homeDecorGridCard(
        item: HomeDecorUnlockItem,
        loadout: HomeDecorLoadout,
        progress: HomeDecorUnlockProgress
    ) -> some View {
        let unlocked = progress.isUnlocked(item)
        let selected = isHomeDecorItemSelected(item, in: loadout)
        let isPlusLocked = !unlocked && item.requirement.isPlus
        let isNew = unlocked && !item.requirement.isPlus && model.unseenUnlockedHomeDecorIDs.contains(item.id)

        Button {
            if unlocked {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                lockedHintMessage = nil
                applyHomeDecorItem(item)
            } else if item.requirement.isPlus {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                lockedHintMessage = nil
                paywallTrigger = .customization
            } else {
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                lockedHintMessage = progress.remainingText(for: item.requirement)
            }
        } label: {
            VStack(spacing: 6) {
                ZStack {
                    if isPlusLocked {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(red: 0.86, green: 0.90, blue: 0.98))
                            .frame(height: 56)
                        Image(systemName: item.symbolName)
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(FoamTheme.ink.opacity(0.24))
                    } else {
                        homeDecorMiniPreview(for: item)
                            .drawingGroup()
                            .opacity(unlocked ? 1.0 : 0.38)
                            .saturation(unlocked ? 1.0 : 0.40)
                    }

                    if !unlocked {
                        Image(systemName: item.requirement.isPlus ? "lock.fill" : "trophy.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(isPlusLocked ? Color(red: 0.20, green: 0.36, blue: 0.78) : FoamTheme.ink.opacity(0.82))
                            .padding(6)
                            .background(Color.white.opacity(0.92), in: Circle())
                            .shadow(color: .black.opacity(isPlusLocked ? 0.14 : 0), radius: 3, y: 1)
                    }
                }
                .frame(height: 60)

                Text(item.title)
                    .font(FoamFont.bold(11.5, relativeTo: .caption))
                    .foregroundStyle(unlocked ? FoamTheme.ink : FoamTheme.ink.opacity(0.60))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if unlocked {
                    Text(selected ? OHText("装着中", "使用中") : (item.requirement == .starter ? OHText("きほん", "基本款") : item.requirement.requirementLabel))
                        .font(FoamFont.medium(10, relativeTo: .caption2))
                        .foregroundStyle(selected ? FoamTheme.warmAccent : FoamTheme.ink.opacity(0.55))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else if item.requirement.isPlus {
                    Text(item.requirement.requirementLabel)
                        .font(FoamFont.bold(9.5, relativeTo: .caption2))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.22, green: 0.56, blue: 0.96),
                                    Color(red: 0.62, green: 0.40, blue: 0.96)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: Capsule()
                        )
                } else {
                    VStack(spacing: 3) {
                        Text(item.requirement.requirementLabel)
                            .font(FoamFont.bold(9.5, relativeTo: .caption2))
                            .foregroundStyle(FoamTheme.warmAccent)
                            .lineLimit(1)

                        GeometryReader { geo in
                            let fraction = progress.progressFraction(for: item.requirement)
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(FoamTheme.ink.opacity(0.10))
                                Capsule()
                                    .fill(FoamTheme.warmAccent.opacity(0.82))
                                    .frame(width: max(0, geo.size.width * fraction))
                            }
                        }
                        .frame(height: 4)
                        .padding(.horizontal, 6)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 118)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(selected ? Color.white.opacity(0.94) : Color.white.opacity(unlocked ? 0.72 : 0.45))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(
                        selected ? FoamTheme.warmAccent : Color.white.opacity(unlocked ? 0.9 : 0.55),
                        lineWidth: selected ? 2.2 : 1
                    )
            }
            .overlay(alignment: .topTrailing) {
                if isNew {
                    Text(OHText("NEW", "新"))
                        .font(.system(size: 8.5, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(FoamTheme.warmAccent, in: Capsule())
                        .padding(5)
                } else if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(FoamTheme.warmAccent, .white)
                        .padding(5)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(OHText("\(item.title)\(selected ? "、選択中" : "")\(unlocked ? "" : "、ロック中")", "\(item.title)\(selected ? "，已選取" : "")\(unlocked ? "" : "，尚未解鎖")"))
    }

    @ViewBuilder
    private func homeDecorMiniPreview(for item: HomeDecorUnlockItem) -> some View {
        ZStack {
            FoamTheme.sky(together: model.isTogetherNow)

            switch item.payload {
            case let .aura(aura):
                if aura == .none {
                    Image(systemName: "nosign")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(FoamTheme.ink.opacity(0.45))
                } else {
                    HomeAuraDecorView(decor: aura, isTogether: model.isTogetherNow, compact: true, animated: false)
                    MascotBubbleAvatar(
                        color: model.localBubbleColor,
                        expression: .smile,
                        decorations: .none,
                        size: 28,
                        animated: false
                    )
                }
            case let .skyMotif(motif):
                if motif == .none {
                    Image(systemName: "nosign")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(FoamTheme.ink.opacity(0.45))
                } else {
                    HomeSkyMotifDecorView(decor: motif, isTogether: model.isTogetherNow, compact: true, animated: false)
                }
            case let .particle(particle):
                if particle == .none {
                    Image(systemName: "nosign")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(FoamTheme.ink.opacity(0.45))
                } else {
                    HomeParticleDecorView(decor: particle, isTogether: model.isTogetherNow, compact: true, animated: false)
                }
            case .titleBadge:
                EmptyView()
            }
        }
        .frame(height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private func titleBadgePickerContent(
        loadout: HomeDecorLoadout,
        progress: HomeDecorUnlockProgress
    ) -> some View {
        let allBadges = HomeDecorCatalog.items(in: .titleBadge)
        let noneItem = allBadges.first(where: \.isNoneSlot)
        let milestoneItems = allBadges.filter {
            if case .completedMissionCount = $0.requirement { return true }
            return false
        }
        let missionItemsRaw = allBadges.filter {
            if case .mission = $0.requirement { return true }
            return false
        }
        let missionItemsSorted = missionItemsRaw.sorted { lhs, rhs in
            let lu = progress.isUnlocked(lhs)
            let ru = progress.isUnlocked(rhs)
            if lu != ru { return lu && !ru }
            return false
        }

        VStack(alignment: .leading, spacing: 14) {
            if let noneItem {
                titleBadgeRowCard(item: noneItem, loadout: loadout, progress: progress)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(OHText("ランク称号（達成数マイルストーン）", "等級稱號（依完成的任務數解鎖）"))
                    .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink.opacity(0.82))

                ForEach(milestoneItems) { item in
                    titleBadgeRowCard(item: item, loadout: loadout, progress: progress)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(OHText("ミッション称号（\(missionItemsSorted.count(where: { progress.isUnlocked($0) }))/\(missionItemsSorted.count)解放）", "任務稱號（已解鎖 \(missionItemsSorted.count(where: { progress.isUnlocked($0) }))/\(missionItemsSorted.count)）"))
                    .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink.opacity(0.82))

                ForEach(missionItemsSorted) { item in
                    titleBadgeRowCard(item: item, loadout: loadout, progress: progress)
                }
            }
        }
    }

    private func titleBadgeRowCard(
        item: HomeDecorUnlockItem,
        loadout: HomeDecorLoadout,
        progress: HomeDecorUnlockProgress
    ) -> some View {
        let unlocked = progress.isUnlocked(item)
        let selected = isHomeDecorItemSelected(item, in: loadout)
        let isNew = unlocked && model.unseenUnlockedHomeDecorIDs.contains(item.id)

        return Button {
            if unlocked {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                lockedHintMessage = nil
                applyHomeDecorItem(item)
            } else if item.requirement.isPlus {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                lockedHintMessage = nil
                paywallTrigger = .customization
            } else {
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                lockedHintMessage = progress.remainingText(for: item.requirement)
            }
        } label: {
            HStack(spacing: 10) {
                if case let .titleBadge(badge) = item.payload, !badge.isNone {
                    HomeTitleBadgeView(badge: badge, isTogether: model.isTogetherNow, compact: false)
                        .opacity(unlocked ? 1.0 : 0.45)
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "nosign")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(FoamTheme.ink.opacity(0.55))
                        Text(OHText("称号を外す", "移除稱號"))
                            .font(FoamFont.bold(13, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink)
                    }
                }

                Spacer(minLength: 4)

                if isNew {
                    Text(OHText("NEW", "新"))
                        .font(.system(size: 9, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(FoamTheme.warmAccent, in: Capsule())
                }

                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(FoamTheme.warmAccent)
                } else if !unlocked {
                    VStack(alignment: .trailing, spacing: 3) {
                        HStack(spacing: 4) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 10, weight: .bold))
                            Text(item.requirement.requirementLabel)
                                .font(FoamFont.bold(10.5, relativeTo: .caption2))
                                .lineLimit(1)
                        }
                        .foregroundStyle(FoamTheme.ink.opacity(0.62))

                        GeometryReader { geo in
                            let fraction = progress.progressFraction(for: item.requirement)
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(FoamTheme.ink.opacity(0.10))
                                Capsule()
                                    .fill(FoamTheme.warmAccent.opacity(0.82))
                                    .frame(width: max(0, geo.size.width * fraction))
                            }
                        }
                        .frame(width: 84, height: 4)
                    }
                } else {
                    Text(OHText("えらぶ", "選擇"))
                        .font(FoamFont.bold(11.5, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.60))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(selected ? Color.white.opacity(0.95) : Color.white.opacity(unlocked ? 0.78 : 0.48))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        selected ? FoamTheme.warmAccent : Color.white.opacity(unlocked ? 0.9 : 0.55),
                        lineWidth: selected ? 2 : 1
                    )
            }
        }
        .buttonStyle(.plain)
    }

    private func homeDecorCategoryHasUnseenItems(_ category: HomeDecorSlotCategory) -> Bool {
        guard !model.unseenUnlockedHomeDecorIDs.isEmpty else { return false }
        return HomeDecorCatalog.items(in: category).contains {
            model.unseenUnlockedHomeDecorIDs.contains($0.id)
        }
    }

    private func isHomeDecorItemSelected(_ item: HomeDecorUnlockItem, in loadout: HomeDecorLoadout) -> Bool {
        switch item.payload {
        case let .aura(value): loadout.aura == value
        case let .skyMotif(value): loadout.skyMotif == value
        case let .particle(value): loadout.particle == value
        case let .titleBadge(value): loadout.titleBadge == value
        }
    }

    private func applyHomeDecorItem(_ item: HomeDecorUnlockItem) {
        var next = model.homeDecorLoadout
        next.apply(item.payload)
        model.setHomeDecorLoadout(next)
    }
}
