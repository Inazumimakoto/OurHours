import OurHoursCore
import SwiftUI

struct PlusPaywallView: View {
    let trigger: PlusPaywallTrigger

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var comparisonColumnWidth = 76.0

    @State private var currentStep: PaywallStep = .hook
    @State private var stepBeforePlans: PaywallStep = .comparison
    @State private var selectedPlan: PlusPlanKind = .yearly
    @State private var showsMemberPlans = false

    private static let eulaURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    private static let privacyURL = URL(string: OHText("https://inazumimakoto.github.io/OurHours/privacy.html", "https://inazumimakoto.github.io/OurHours/zh-Hant/privacy.html"))!

    private static let ink = FoamTheme.ink
    private static let skyAccent = Color(red: 0.24, green: 0.56, blue: 0.94)
    private static let coralAccent = Color(red: 0.95, green: 0.42, blue: 0.56)
    private static let lavenderAccent = Color(red: 0.55, green: 0.44, blue: 0.94)
    private static let mintAccent = Color(red: 0.14, green: 0.68, blue: 0.54)
    private static let goldAccent = Color(red: 0.84, green: 0.56, blue: 0.12)

    init(trigger: PlusPaywallTrigger = .settings) {
        self.trigger = trigger
    }

    private var plusManager: StoreKitEntitlementManager { model.plusManager }

    private var trialDays: Int? {
        guard plusManager.hasLoadedProducts, !plusManager.isLoadingProducts,
              plusManager.isEligibleForYearlyIntroOffer, plusManager.yearlyTrialDays > 0 else { return nil }
        return plusManager.yearlyTrialDays
    }

    var body: some View {
        let status = model.resolvedPlusStatus
        let screen = screen(for: status)

        VStack(spacing: 0) {
            topBar(for: screen)
                .padding(.horizontal, 20)
                .padding(.top, 8)

            ScrollView {
                VStack(spacing: 16) {
                    switch screen {
                    case .hook: hookScreen
                    case .comparison: comparisonScreen
                    case .plans, .memberPlans: plansScreen(status: status)
                    case .status: statusScreen(status)
                    }
                }
                .frame(maxWidth: 460)
                .padding(.horizontal, 22)
                .padding(.top, 6)
                .padding(.bottom, 18)
                .frame(maxWidth: .infinity)
            }
            .id(screen)
            .transition(.opacity)

            bottomDock(for: screen, status: status)
                .frame(maxWidth: 460)
                .padding(.horizontal, 22)
                .padding(.top, 10)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity)
                .background(
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .overlay(alignment: .top) {
                            Rectangle().fill(Color.white.opacity(0.7)).frame(height: 1)
                        }
                        .ignoresSafeArea(edges: .bottom)
                )
        }
        .background { paywallBackground.ignoresSafeArea() }
        .foregroundStyle(Self.ink)
        .preferredColorScheme(.light)
        .onAppear { plusManager.clearFeedback() }
        .task {
            if !plusManager.hasLoadedProducts {
                await plusManager.loadProducts()
            }
        }
        .task {
            if !plusManager.hasCompletedInitialEntitlementRefresh {
                await plusManager.refreshEntitlements()
            }
        }
        .onDisappear { plusManager.clearFeedback() }
    }

    private func screen(for status: ResolvedPlusStatus) -> Screen {
        if status.isPlus {
            if showsMemberPlans {
                switch status.source {
                case .partnerShared, .ownSubscription:
                    return .memberPlans
                default:
                    break
                }
            }
            return .status
        }
        switch currentStep {
        case .hook: return .hook
        case .comparison: return .comparison
        case .plans: return .plans
        }
    }

    // MARK: - Navigation

    private func topBar(for screen: Screen) -> some View {
        ZStack {
            if screen == .status || screen == .memberPlans {
                plusWordmark
            } else {
                HStack(spacing: 6) {
                    ForEach(PaywallStep.allCases, id: \.self) { step in
                        Capsule()
                            .fill(step.rawValue <= currentStep.rawValue ? Self.skyAccent : Self.ink.opacity(0.14))
                            .frame(width: step == currentStep ? 34 : 22, height: 5)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OHText("ステップ \(currentStep.rawValue + 1) / \(PaywallStep.allCases.count)", "步驟 \(currentStep.rawValue + 1) / \(PaywallStep.allCases.count)"))
            }

            HStack {
                if screen == .comparison || screen == .plans || screen == .memberPlans {
                    navigationButton("chevron.left", label: OHText("戻る", "返回")) {
                        switch screen {
                        case .memberPlans:
                            withAnimation(stepAnimation) { showsMemberPlans = false }
                        case .plans:
                            go(to: stepBeforePlans)
                        default:
                            go(to: .hook)
                        }
                    }
                    .disabled(plusManager.isOperationInFlight)
                }
                Spacer()
                navigationButton("xmark", label: OHText("閉じる", "關閉")) { dismiss() }
            }
        }
        .frame(minHeight: 44)
    }

    private func navigationButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Self.ink.opacity(0.84))
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(0.85), in: Circle())
                .overlay { Circle().strokeBorder(Color.white, lineWidth: 1) }
                .shadow(color: Self.ink.opacity(0.08), radius: 5, y: 2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var stepAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.24) }

    private func go(to step: PaywallStep) {
        withAnimation(stepAnimation) {
            if step == .plans { stepBeforePlans = currentStep }
            currentStep = step
        }
    }

    // MARK: - Unified Bottom Dock (Identical Primary Button Height & Position Across Steps)

    @ViewBuilder
    private func bottomDock(for screen: Screen, status: ResolvedPlusStatus) -> some View {
        switch screen {
        case .hook:
            VStack(spacing: 6) {
                primaryButton(trialDays == nil ? OHText("特徴を見る", "查看特色") : OHText("無料で体験してみる", "免費試用")) {
                    go(to: .comparison)
                }
                HStack(spacing: 16) {
                    secondaryButton(OHText("すべてのプランを見る", "查看所有方案")) { go(to: .plans) }
                    secondaryButton(OHText("あとで", "稍後再說"), tint: Self.ink.opacity(0.55)) { dismiss() }
                }
                .frame(minHeight: 44)
            }

        case .comparison:
            VStack(spacing: 6) {
                primaryButton(trialDays == nil ? OHText("プランを選ぶ", "選擇方案") : OHText("無料で試せるプランを見る", "查看可免費試用的方案")) {
                    go(to: .plans)
                }
                HStack {
                    restoreButton
                }
                .frame(minHeight: 44)
            }

        case .plans, .memberPlans:
            let currentPlan = activeSubscriptionPlan(from: status.source)
            let selectedCurrentPlan = currentPlan == selectedPlan
            let hasPrice = plusManager.hasLoadedProducts && plusManager.product(for: selectedPlan) != nil
            let isLoading = plusManager.isLoadingProducts
                || (!plusManager.hasLoadedProducts && plusManager.productLoadError == nil)
            let needsRetry = !hasPrice && !isLoading && !selectedCurrentPlan
            let isBusy = plusManager.isOperationInFlight || isLoading || !plusManager.hasCompletedInitialEntitlementRefresh

            VStack(spacing: 6) {
                if needsRetry {
                    primaryButton(OHText("料金を再読み込み", "重新載入價格")) {
                        Task { await plusManager.loadProducts() }
                    }
                    .disabled(plusManager.isOperationInFlight)
                } else {
                    purchaseButton(isCurrentPlan: selectedCurrentPlan, isBusy: isBusy, hasPrice: hasPrice)
                }
                legalFooterRow
            }

        case .status:
            VStack(spacing: 6) {
                primaryButton(OHText("閉じる", "關閉")) { dismiss() }
                legalFooterRow
            }
        }
    }

    // MARK: - Hook (Step 1)

    private var hookScreen: some View {
        VStack(spacing: 16) {
            hookHero

            VStack(spacing: 4) {
                ForEach(PaywallBenefit.allCases, id: \.self) { benefit in
                    benefitRow(benefit)
                }
            }
            .padding(10)
            .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(Color.white, lineWidth: 1.2)
            }
            .shadow(color: Self.ink.opacity(0.08), radius: 14, y: 5)
        }
    }

    private var hookHero: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .bottom) {
                Ellipse()
                    .fill(
                        RadialGradient(
                            colors: [Self.skyAccent.opacity(0.24), Self.coralAccent.opacity(0.14), .clear],
                            center: .center, startRadius: 8, endRadius: 105
                        )
                    )
                    .frame(width: 240, height: 124)

                HStack(spacing: -6) {
                    MascotBubbleAvatar(
                        color: model.localBubbleColor,
                        expression: model.localBubbleExpression == .classic ? .starry : model.localBubbleExpression,
                        decorations: model.localBubbleDecorations,
                        size: 72,
                        animated: !reduceMotion,
                        index: 0,
                        isTogether: true
                    )
                    .rotationEffect(.degrees(-8))
                    MascotBubbleAvatar(
                        color: model.snapshot.isPaired ? model.partnerBubbleColor : .sakuraPink,
                        expression: model.snapshot.isPaired ? model.partnerBubbleExpression : .smile,
                        expressionRotationPool: model.partnerBubbleExpressionRotation,
                        decorations: model.partnerBubbleDecorations,
                        size: 66,
                        animated: !reduceMotion,
                        index: 1,
                        isTogether: true
                    )
                    .rotationEffect(.degrees(9))
                    .offset(y: -8)
                }
                .padding(.bottom, 24)
                .accessibilityHidden(true)

                plusWordmark
            }
            .frame(height: 118)

            if let highlight = triggerHighlight {
                pill(highlight, tint: highlightedBenefit?.tint ?? Self.skyAccent)
            }

            Text(trigger.heroTitle)
                .font(FoamFont.bold(25, relativeTo: .title))
                .foregroundStyle(Self.ink)
                .accessibilityAddTraits(.isHeader)
            Text(trigger.heroSubtitle)
                .font(FoamFont.medium(13.5, relativeTo: .footnote))
                .foregroundStyle(Self.ink.opacity(0.72))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var highlightedBenefit: PaywallBenefit? {
        switch trigger {
        case .settings: nil
        case .videoUpload, .photoLimit: .backup
        case .recap: .reports
        case .widget: .widgets
        case .customization: .decor
        }
    }

    private var triggerHighlight: String? {
        switch trigger {
        case .settings: nil
        case .videoUpload: OHText("動画を保存", "儲存影片")
        case .photoLimit: OHText("写真の上限を解除", "解除照片數量限制")
        case .recap: OHText("ふたりレポート", "兩人回顧")
        case .widget: OHText("ウィジェット", "小工具")
        case .customization: OHText("泡テーマ・ホームデコ", "泡泡主題與首頁裝飾")
        }
    }

    private func benefitRow(_ benefit: PaywallBenefit) -> some View {
        let isHighlighted = benefit == highlightedBenefit

        return HStack(spacing: 11) {
            Image(systemName: benefit.icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(
                    LinearGradient(colors: [benefit.tint, benefit.tint.opacity(0.75)], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(benefit.title)
                    .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                    .foregroundStyle(Self.ink)
                if benefit == .reports {
                    Text(OHText("無料のマップとあわせて振り返る", "搭配免費地圖重溫回憶"))
                        .font(FoamFont.medium(11.5, relativeTo: .caption))
                        .foregroundStyle(Self.ink.opacity(0.66))
                }
            }
            .accessibilityElement(children: .combine)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isHighlighted ? benefit.tint.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Comparison (Step 2)

    private var comparisonScreen: some View {
        VStack(spacing: 16) {
            sectionHeading(OHText("Free と Plus のちがい", "Free 和 Plus 的差異"))
            comparisonTable
            sharingCard
            feedbackBanner(showProductError: false)
        }
    }

    private var comparisonTable: some View {
        let columnWidth = min(comparisonColumnWidth, 88)

        return Grid(horizontalSpacing: 5, verticalSpacing: 0) {
            GridRow {
                Text(OHText("機能", "功能"))
                    .font(FoamFont.bold(12, relativeTo: .caption))
                    .foregroundStyle(Self.ink.opacity(0.62))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 12)
                pill("Free", tint: Self.ink.opacity(0.7))
                    .frame(width: columnWidth)
                Text("Plus")
                    .font(FoamFont.bold(11, relativeTo: .caption))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        LinearGradient(colors: [Self.skyAccent, Self.lavenderAccent], startPoint: .leading, endPoint: .trailing),
                        in: Capsule()
                    )
                    .frame(width: columnWidth)
            }
            .padding(.vertical, 10)
            .accessibilityHidden(true)

            ForEach(ComparisonFeature.allCases, id: \.self) { feature in
                Divider()
                    .overlay(Self.ink.opacity(0.08))
                    .gridCellUnsizedAxes(.horizontal)
                    .padding(.horizontal, 10)

                GridRow {
                    Text(feature.title)
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Self.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 12)
                    comparisonValue(feature.free, tint: Self.ink.opacity(0.55))
                        .frame(width: columnWidth)
                    comparisonValue(feature.plus, tint: Self.skyAccent)
                        .frame(width: columnWidth)
                }
                .padding(.vertical, 9)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(OHText("\(feature.title)、Freeは\(spokenValue(feature.free))、Plusは\(spokenValue(feature.plus))", "\(feature.title)，Free \(spokenValue(feature.free))，Plus \(spokenValue(feature.plus))"))
            }
        }
        .padding(.vertical, 4)
        .padding(.trailing, 4)
        .background(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Self.skyAccent.opacity(0.14), Self.lavenderAccent.opacity(0.12)],
                        startPoint: .top, endPoint: .bottom
                    )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Self.skyAccent.opacity(0.35), lineWidth: 1.2)
                }
                .frame(width: columnWidth)
                .padding(4)
        }
        .background(Color.white.opacity(0.90), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white, lineWidth: 1.2)
        }
        .shadow(color: Self.ink.opacity(0.08), radius: 14, y: 5)
    }

    private func comparisonValue(_ value: String, tint: Color) -> some View {
        Text(value)
            .font(FoamFont.bold(11, relativeTo: .caption))
            .foregroundStyle(tint)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 3)
    }

    private func spokenValue(_ value: String) -> String {
        switch value {
        case "✓": OHText("利用可能", "可使用")
        case "ー": OHText("対象外", "不包含")
        case OHText("✓ 全種類", "✓ 全部款式"): OHText("全種類を利用可能", "可使用全部款式")
        default: value
        }
    }

    // MARK: - Plans and StoreKit (Step 3)

    private func plansScreen(status: ResolvedPlusStatus) -> some View {
        let currentPlan = activeSubscriptionPlan(from: status.source)
        let isLoading = plusManager.isLoadingProducts
            || (!plusManager.hasLoadedProducts && plusManager.productLoadError == nil)

        return VStack(spacing: 14) {
            sectionHeading(
                OHText("プランを選択", "選擇方案"),
                subtitle: trialDays.map { OHText("対象の方は年間プランを\($0)日間無料で体験できます。", "符合資格者可免費試用年繳方案 \($0) 天。") }
            )

            if isLoading && !plusManager.hasLoadedProducts {
                ProgressView(OHText("App Store から料金を読み込み中", "正在從 App Store 載入價格"))
                    .tint(Self.skyAccent)
                    .padding(.vertical, 28)
            } else if plusManager.hasLoadedProducts {
                VStack(spacing: 10) {
                    ForEach(PlusPlanKind.allCases) { plan in
                        planCard(plan, isCurrentPlan: plan == currentPlan)
                    }
                }
            }

            sharingCard

            if let summary = billingSummaryText(for: selectedPlan, currentPlan: currentPlan) {
                Text(summary)
                    .font(FoamFont.medium(11.5, relativeTo: .caption))
                    .foregroundStyle(Self.ink.opacity(0.75))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(13)
                    .background(Color.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

            feedbackBanner(showProductError: true)
        }
    }

    private func planCard(_ plan: PlusPlanKind, isCurrentPlan: Bool) -> some View {
        let isSelected = selectedPlan == plan
        let tint: Color = switch plan {
        case .yearly: Self.skyAccent
        case .lifetime: Self.goldAccent
        case .monthly: Self.lavenderAccent
        }

        return Button {
            withAnimation(stepAnimation) { selectedPlan = plan }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        planBadges(for: plan, isCurrentPlan: isCurrentPlan)
                    }
                    .fixedSize(horizontal: true, vertical: false)

                    VStack(alignment: .leading, spacing: 5) {
                        planBadges(for: plan, isCurrentPlan: isCurrentPlan)
                    }
                }

                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        planTitle(plan, isSelected: isSelected, tint: tint)
                            .fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 7)
                        planPrice(plan)
                            .fixedSize(horizontal: true, vertical: false)
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        planTitle(plan, isSelected: isSelected, tint: tint)
                        planPrice(plan)
                    }
                }

                planDetails(plan)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.96) : Color.white.opacity(0.72))
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(tint.opacity(0.08))
                        }
                    }
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(isSelected ? tint : Color.white, lineWidth: isSelected ? 2.2 : 1.2)
            }
            .shadow(color: isSelected ? tint.opacity(0.20) : Self.ink.opacity(0.06), radius: isSelected ? 12 : 6, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .disabled(plusManager.isOperationInFlight)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private func planBadges(for plan: PlusPlanKind, isCurrentPlan: Bool) -> some View {
        if isCurrentPlan {
            pill(OHText("契約中", "已訂閱"), tint: Self.skyAccent)
        }
        switch plan {
        case .yearly:
            if let trialDays, !isCurrentPlan {
                pill(OHText("\(trialDays)日間無料", "免費試用 \(trialDays) 天"), tint: Self.mintAccent)
            }
            if let savings = plusManager.yearlySavingsPercent() {
                pill(OHText("月間プラン比 \(savings)% OFF", "比月繳方案省 \(savings)%"), tint: Self.lavenderAccent)
            } else {
                pill(OHText("一番人気", "最受歡迎"), tint: Self.lavenderAccent)
            }
        case .lifetime:
            pill(OHText("ずっと使える", "永久使用"), tint: Self.goldAccent)
            pill(OHText("1回払い・ふたり共有", "一次付費，兩人共享"), tint: Self.ink.opacity(0.72))
        case .monthly:
            EmptyView()
        }
    }

    private func planTitle(_ plan: PlusPlanKind, isSelected: Bool, tint: Color) -> some View {
        Label {
            Text(plan.title)
                .font(FoamFont.bold(16, relativeTo: .headline))
                .foregroundStyle(Self.ink)
        } icon: {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? tint : Self.ink.opacity(0.32))
                .accessibilityHidden(true)
        }
    }

    private func planPrice(_ plan: PlusPlanKind) -> some View {
        let price = plusManager.displayPrice(for: plan)
        let suffix: String = switch plan {
        case .yearly: " / 年"
        case .monthly: " / 月"
        case .lifetime: ""
        }

        return Text(price.map { $0 + suffix } ?? OHText("料金未取得", "尚未取得價格"))
            .font(price == nil ? FoamFont.medium(12, relativeTo: .caption) : FoamFont.bold(20, relativeTo: .title3))
            .foregroundStyle(price == nil ? Self.ink.opacity(0.55) : Self.ink)
            .monospacedDigit()
    }

    @ViewBuilder
    private func planDetails(_ plan: PlusPlanKind) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            switch plan {
            case .yearly:
                if let monthly = plusManager.monthlyEquivalentPrice(for: plan) {
                    Text(OHText("月換算 約 \(monthly) / 月", "平均每月約 \(monthly)"))
                }
                if let perPerson = plusManager.perPersonMonthlyOrOneTimePrice(for: plan) {
                    Text(OHText("ふたりで使うと1人あたり 約 \(perPerson) / 月", "兩人共享，每人每月約 \(perPerson)"))
                }
            case .lifetime:
                if let perPerson = plusManager.perPersonMonthlyOrOneTimePrice(for: plan) {
                    Text(OHText("ふたりで使うと1人あたり 約 \(perPerson)", "兩人共享，每人約 \(perPerson)"))
                }
            case .monthly:
                Text(OHText("いつでも解約可能", "隨時可以取消"))
            }
        }
        .font(FoamFont.medium(12, relativeTo: .caption))
        .foregroundStyle(Self.ink.opacity(0.68))
    }

    private func billingSummaryText(for plan: PlusPlanKind, currentPlan: PlusPlanKind?) -> String? {
        if plan == currentPlan {
            return OHText("ご契約中のプランです。変更・解約はサブスクリプション管理画面から行えます。", "你已訂閱此方案。請前往「管理訂閱」變更或取消。")
        }
        guard let price = plusManager.displayPrice(for: plan) else {
            if plusManager.isLoadingProducts { return nil }
            return plusManager.hasLoadedProducts ? OHText("このプランの料金を取得できませんでした。", "無法取得此方案的價格。") : nil
        }

        let cancellation = OHText("更新日の24時間前までに解約しない限り自動更新されます。解約はiPhoneの「設定」→「Apple Account」→「サブスクリプション」から行えます。", "除非在續訂前至少 24 小時取消，否則訂閱將自動續訂。若要取消，請前往 iPhone 的「設定」→「Apple 帳號」→「訂閱項目」。")
        switch plan {
        case .yearly:
            if let trialDays {
                return OHText("OurHours Plus の全機能を\(trialDays)日間無料で使えます。無料期間が終了すると、購入者の Apple Account に年額\(price)が請求されます。課金を避けるには無料期間が終わる24時間前までに解約してください。\(cancellation)", "免費試用 OurHours Plus 所有功能 \(trialDays) 天。試用期結束後，將向購買者的 Apple 帳號收取每年 \(price) 的費用。如不想付費，請在試用期結束前至少 24 小時取消。\(cancellation)")
            }
            return OHText("OurHours Plus の全機能を1年間利用でき、購入者の Apple Account に年額\(price)が請求されます。\(cancellation)", "可使用 OurHours Plus 所有功能一年。將向購買者的 Apple 帳號收取每年 \(price) 的費用。\(cancellation)")
        case .monthly:
            return OHText("OurHours Plus の全機能を1か月間利用でき、購入者の Apple Account に月額\(price)が請求されます。\(cancellation)", "可使用 OurHours Plus 所有功能一個月。將向購買者的 Apple 帳號收取每月 \(price) 的費用。\(cancellation)")
        case .lifetime:
            let existingSubscription = currentPlan == nil
                ? ""
                : OHText("契約中のサブスクリプションは継続します。重複課金を避けるには「設定」→「Apple Account」→「サブスクリプション」で解約してください。", "現有訂閱仍會繼續。為避免重複付費，請前往「設定」→「Apple 帳號」→「訂閱項目」取消訂閱。")
            return OHText("購入者の Apple Account に\(price)が1回だけ請求されます。OurHours Plus の全機能を期限なしで利用できます。\(existingSubscription)", "將向購買者的 Apple 帳號一次收取 \(price)。可永久使用 OurHours Plus 所有功能。\(existingSubscription)")
        }
    }

    private func purchaseButton(isCurrentPlan: Bool, isBusy: Bool, hasPrice: Bool) -> some View {
        let plan = selectedPlan

        return primaryButton(
            ctaButtonTitle(for: plan, isCurrentPlan: isCurrentPlan),
            isLoading: plusManager.isPurchasing || (!isCurrentPlan && isBusy && !plusManager.isRestoring)
        ) {
            if isCurrentPlan {
                Task { await plusManager.showManageSubscriptions() }
            } else {
                Task {
                    let outcome = await plusManager.purchase(plan: plan)
                    if case .purchased = outcome {
                        showsMemberPlans = false
                        let status = model.resolvedPlusStatus
                        if !status.hasRedundantSubscriptionWithLifetime && !status.hasUnverifiedSubscriptionWithLifetime {
                            dismiss()
                        }
                    }
                }
            }
        }
        .disabled(isCurrentPlan ? plusManager.isOperationInFlight : (isBusy || !hasPrice))
    }

    private func ctaButtonTitle(for plan: PlusPlanKind, isCurrentPlan: Bool) -> String {
        if isCurrentPlan { return OHText("サブスクリプションを管理", "管理訂閱") }
        if plusManager.isPurchasing { return OHText("購入を確認中…", "正在確認購買項目…") }
        if plusManager.isLoadingProducts || !plusManager.hasLoadedProducts || !plusManager.hasCompletedInitialEntitlementRefresh {
            return OHText("料金・購入状況を確認中…", "正在確認價格和購買狀態…")
        }
        switch plan {
        case .yearly:
            return trialDays.map { OHText("\($0)日間の無料体験を始める", "開始免費試用 \($0) 天") } ?? OHText("年間プランを始める", "訂閱年繳方案")
        case .lifetime:
            return OHText("買い切りで購入する", "一次買斷")
        case .monthly:
            return OHText("月間プランを始める", "訂閱月繳方案")
        }
    }

    private var restoreButton: some View {
        Button {
            Task { await plusManager.restorePurchases() }
        } label: {
            HStack(spacing: 6) {
                if plusManager.isRestoring {
                    ProgressView().controlSize(.small)
                }
                Text(plusManager.isRestoring ? OHText("購入を復元中…", "正在回復購買項目…") : OHText("購入を復元", "回復購買項目"))
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .font(FoamFont.bold(12.5, relativeTo: .footnote))
        .foregroundStyle(Self.skyAccent)
        .disabled(plusManager.isOperationInFlight)
    }

    private var legalFooterRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                restoreButton
                termsLink
                privacyLink
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(spacing: 0) {
                restoreButton
                HStack(spacing: 16) {
                    termsLink
                    privacyLink
                }
            }
        }
        .font(FoamFont.medium(11.5, relativeTo: .caption))
        .foregroundStyle(Self.ink.opacity(0.68))
        .frame(minHeight: 44)
    }

    private var termsLink: some View {
        Link(destination: Self.eulaURL) {
            Text(OHText("利用規約", "使用條款")).frame(minHeight: 36).contentShape(Rectangle())
        }
    }

    private var privacyLink: some View {
        Link(destination: Self.privacyURL) {
            Text(OHText("プライバシーポリシー", "隱私權政策")).frame(minHeight: 36).contentShape(Rectangle())
        }
    }

    @ViewBuilder
    private func feedbackBanner(showProductError: Bool) -> some View {
        if let message = plusManager.errorMessage ?? (showProductError ? plusManager.productLoadError : nil) {
            notice("exclamationmark.circle.fill", title: nil, detail: message, tint: Self.coralAccent)
        } else if let message = plusManager.statusBannerMessage {
            notice("info.circle.fill", title: nil, detail: message, tint: Self.mintAccent)
        } else if let pending = plusManager.pendingProductID {
            let title = PlusPlanKind.allCases.first { $0.productID == pending }?.title ?? "Plus"
            notice("clock.fill", title: nil, detail: OHText("\(title)の購入は承認待ちです。承認後に自動で有効になります。", "\(title)的購買申請正在等待核准。核准後將自動啟用。"), tint: Self.goldAccent)
        }
    }

    // MARK: - Active Plus

    private func statusScreen(_ status: ResolvedPlusStatus) -> some View {
        VStack(spacing: 16) {
            sectionHeading(OHText("OurHours Plus 利用中", "正在使用 OurHours Plus"))

            if status.hasRedundantSubscriptionWithLifetime {
                notice(
                    "exclamationmark.triangle.fill",
                    title: OHText("サブスクリプションの自動更新が残っています", "訂閱仍會自動續訂"),
                    detail: OHText("買い切りを購入後も契約中のプランは継続します。重複課金を避けるには管理画面で解約してください。", "買斷後，現有訂閱仍會繼續。為避免重複付費，請前往「管理訂閱」取消訂閱。"),
                    tint: Self.goldAccent
                )
                manageSubscriptionsButton
            } else if status.hasUnverifiedSubscriptionWithLifetime {
                notice(
                    "info.circle.fill",
                    title: OHText("サブスクリプションの更新状況を確認中", "正在確認續訂狀態"),
                    detail: OHText("買い切りプランは有効です。既存の契約状況は管理画面で確認できます。", "買斷方案已生效。你可以在「管理訂閱」查看現有訂閱。"),
                    tint: Self.skyAccent
                )
                manageSubscriptionsButton
            }

            switch status.source {
            case .ownLifetime:
                notice("crown.fill", title: OHText("買い切りプラン", "買斷方案"), detail: OHText("OurHours Plusの全機能を期限なしで利用できます。ペアの相手にも自動で共有されます。", "永久使用 OurHours Plus 所有功能，並自動與配對的另一半共享。"), tint: Self.goldAccent)
            case let .partnerShared(kind, _):
                notice(
                    "person.2.fill",
                    title: OHText("パートナーのPlusを共有中", "正在使用另一半共享的 Plus"),
                    detail: OHText("パートナーが\(grantTitle(kind))を利用中です。あなたも追加料金なしでPlusの全機能を使えます。", "另一半正在使用\(grantTitle(kind))，你也可以使用 Plus 的所有功能，無須額外付費。"),
                    tint: Self.mintAccent
                )
                secondaryButton(OHText("自分の Apple Account でも購入する", "也用自己的 Apple 帳號購買")) { showMemberPlans(currentPlan: nil) }
            case let .ownSubscription(kind, expiresAt, isInTrial, willAutoRenew):
                notice(
                    "checkmark.seal.fill",
                    title: grantTitle(kind) + (isInTrial ? OHText("（無料体験中）", "（免費試用中）") : ""),
                    detail: subscriptionDetail(expiresAt: expiresAt, willAutoRenew: willAutoRenew),
                    tint: Self.mintAccent
                )
                manageSubscriptionsButton
                secondaryButton(OHText("ほかのプランを見る", "查看其他方案")) { showMemberPlans(currentPlan: activeSubscriptionPlan(from: status.source)) }
            case .debugOverride:
                notice("checkmark.seal.fill", title: OHText("Plus 有効", "Plus 已啟用"), detail: OHText("デバッグ設定により OurHours Plus が有効になっています。", "已透過偵錯設定啟用 OurHours Plus。"), tint: Self.mintAccent)
            case .free:
                EmptyView()
            }

            feedbackBanner(showProductError: false)
        }
    }

    private var manageSubscriptionsButton: some View {
        secondaryButton(OHText("サブスクリプションを管理", "管理訂閱")) {
            Task { await plusManager.showManageSubscriptions() }
        }
        .disabled(plusManager.isOperationInFlight)
    }

    private func showMemberPlans(currentPlan: PlusPlanKind?) {
        selectedPlan = currentPlan == .yearly ? .lifetime : .yearly
        withAnimation(stepAnimation) { showsMemberPlans = true }
    }

    private func activeSubscriptionPlan(from source: PlusAccessSource) -> PlusPlanKind? {
        guard case let .ownSubscription(kind, _, _, _) = source else { return nil }
        switch kind {
        case .yearly: return .yearly
        case .monthly: return .monthly
        case .lifetime: return nil
        }
    }

    private func grantTitle(_ kind: PlusGrantKind) -> String {
        switch kind {
        case .yearly: OHText("年間プラン", "年繳方案")
        case .monthly: OHText("月間プラン", "月繳方案")
        case .lifetime: OHText("買い切りプラン", "買斷方案")
        }
    }

    private func subscriptionDetail(expiresAt: Date?, willAutoRenew: Bool?) -> String {
        let date = expiresAt?.formatted(date: .abbreviated, time: .omitted)
        switch willAutoRenew {
        case true: return date.map { OHText("次回更新日 \($0)", "下次續訂日期：\($0)") } ?? OHText("自動更新オン", "已開啟自動續訂")
        case false: return date.map { OHText("自動更新オフ・\($0)まで利用可能", "已關閉自動續訂，可使用至 \($0)") } ?? OHText("自動更新オフ", "已關閉自動續訂")
        case nil: return date.map { OHText("有効期限 \($0)・更新状況を確認中", "有效期限：\($0)，正在確認續訂狀態") } ?? OHText("更新状況を確認中", "正在確認續訂狀態")
        }
    }

    // MARK: - Shared Bright Pastel Styling

    private var paywallBackground: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.89, green: 0.94, blue: 1.00),
                    Color(red: 0.99, green: 0.94, blue: 0.97),
                    Color(red: 1.00, green: 0.97, blue: 0.92)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(colors: [Self.skyAccent.opacity(0.18), .clear], center: .topTrailing, startRadius: 12, endRadius: 320)
            RadialGradient(colors: [Self.coralAccent.opacity(0.14), .clear], center: .bottomLeading, startRadius: 12, endRadius: 280)
        }
        .accessibilityHidden(true)
    }

    private var plusWordmark: some View {
        Label("OurHours Plus", systemImage: "sparkles")
            .font(FoamFont.bold(13, relativeTo: .subheadline))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .foregroundStyle(.white)
            .background(
                LinearGradient(colors: [Self.skyAccent, Self.lavenderAccent], startPoint: .leading, endPoint: .trailing),
                in: Capsule()
            )
            .shadow(color: Self.lavenderAccent.opacity(0.32), radius: 8, y: 3)
    }

    private func sectionHeading(_ title: String, subtitle: String? = nil) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(FoamFont.bold(25, relativeTo: .title))
                .foregroundStyle(Self.ink)
                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(FoamFont.medium(13, relativeTo: .footnote))
                    .foregroundStyle(Self.ink.opacity(0.70))
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var sharingCard: some View {
        notice(
            "person.2.fill",
            title: OHText("1人がPlusになると、ふたりとも使える", "一人升級 Plus，兩人都能用"),
            detail: OHText("ペアをつなぐだけでパートナーにも追加料金なしで共有されます。", "配對後即可和另一半共享，無須額外付費。"),
            tint: Self.mintAccent
        )
    }

    private func notice(_ icon: String, title: String?, detail: String?, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                if let title {
                    Text(title)
                        .font(FoamFont.bold(13, relativeTo: .subheadline))
                        .foregroundStyle(Self.ink)
                }
                if let detail {
                    Text(detail)
                        .font(FoamFont.medium(12, relativeTo: .caption))
                        .foregroundStyle(Self.ink.opacity(0.76))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(tint.opacity(0.32), lineWidth: 1.2)
        }
        .shadow(color: Self.ink.opacity(0.05), radius: 8, y: 3)
        .accessibilityElement(children: .combine)
    }

    private func pill(_ title: String, tint: Color) -> some View {
        Text(title)
            .font(FoamFont.bold(11, relativeTo: .caption))
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(tint.opacity(0.13), in: Capsule())
    }

    private func primaryButton(_ title: String, isLoading: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView().tint(.white)
                }
                Text(title)
                    .font(FoamFont.bold(16, relativeTo: .body))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                LinearGradient(colors: [Self.skyAccent, Self.lavenderAccent], startPoint: .leading, endPoint: .trailing),
                in: Capsule()
            )
            .shadow(color: Self.skyAccent.opacity(0.28), radius: 10, y: 4)
            .contentShape(Capsule())
        }
        .buttonStyle(PrimaryButtonStyle(reduceMotion: reduceMotion))
    }

    private func secondaryButton(_ title: String, tint: Color = PlusPaywallView.skyAccent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(FoamFont.bold(13, relativeTo: .footnote))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(tint)
    }

    private enum PaywallStep: Int, CaseIterable {
        case hook, comparison, plans
    }

    private enum Screen: Hashable {
        case hook, comparison, plans, memberPlans, status
    }

    private enum PaywallBenefit: CaseIterable {
        case backup, reports, widgets, decor, sharing

        var title: String {
            switch self {
            case .backup: OHText("無制限の写真・動画", "照片和影片不限量")
            case .reports: OHText("月間・年間ふたりレポート", "兩人的每月與年度回顧")
            case .widgets: OHText("ホーム・ロック画面ウィジェット", "主畫面與鎖定畫面小工具")
            case .decor: OHText("限定泡テーマ＆ホームデコ", "限定泡泡主題與首頁裝飾")
            case .sharing: OHText("1人の購入でふたりとも使える", "一人購買，兩人共享")
            }
        }

        var icon: String {
            switch self {
            case .backup: "photo.on.rectangle.angled"
            case .reports: "chart.bar.xaxis"
            case .widgets: "rectangle.grid.2x2.fill"
            case .decor: "sparkles"
            case .sharing: "person.2.fill"
            }
        }

        @MainActor var tint: Color {
            switch self {
            case .backup: PlusPaywallView.coralAccent
            case .reports: PlusPaywallView.lavenderAccent
            case .widgets: PlusPaywallView.skyAccent
            case .decor: PlusPaywallView.goldAccent
            case .sharing: PlusPaywallView.mintAccent
            }
        }
    }

    private enum ComparisonFeature: CaseIterable {
        case records, backup, reports, widgets, decor, sharing

        var title: String {
            switch self {
            case .records: OHText("自動出会い記録・タイムライン・マップ", "自動記錄相處時間、時間軸與地圖")
            case .backup: OHText("写真・動画バックアップ", "照片與影片備份")
            case .reports: OHText("月間・年間ふたりレポート", "兩人的每月與年度回顧")
            case .widgets: OHText("ホーム・ロック画面ウィジェット", "主畫面與鎖定畫面小工具")
            case .decor: OHText("限定泡テーマ・ホームデコ", "限定泡泡主題與首頁裝飾")
            case .sharing: OHText("ふたり共有（1人分の購入で適用）", "兩人共享（一人購買即可）")
            }
        }

        var free: String {
            switch self {
            case .records: "✓"
            case .backup: OHText("\(PlusFeatureLimits.freePhotoLimit)枚まで", "最多 \(PlusFeatureLimits.freePhotoLimit) 張")
            case .decor: OHText("基本のみ", "僅基本款")
            case .reports, .widgets, .sharing: "ー"
            }
        }

        var plus: String {
            switch self {
            case .backup: OHText("無制限・動画", "不限張數，含影片")
            case .decor: OHText("✓ 全種類", "✓ 全部款式")
            case .records, .reports, .widgets, .sharing: "✓"
            }
        }
    }

    private struct PrimaryButtonStyle: ButtonStyle {
        let reduceMotion: Bool
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(!reduceMotion && configuration.isPressed ? 0.98 : 1)
                .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1) : 0.48)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: configuration.isPressed)
        }
    }
}

extension View {
    /// Use a dedicated presentation node so this cover can coexist with sibling covers.
    func plusPaywallCover(trigger: Binding<PlusPaywallTrigger?>, onDismiss: (() -> Void)? = nil) -> some View {
        background {
            Color.clear
                .fullScreenCover(item: trigger, onDismiss: onDismiss) { trigger in
                    PlusPaywallView(trigger: trigger)
                }
        }
    }

    func plusPaywallCover(item: Binding<PlusPaywallTrigger?>) -> some View {
        plusPaywallCover(trigger: item)
    }
}
