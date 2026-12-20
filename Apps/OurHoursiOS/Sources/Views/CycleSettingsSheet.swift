import OurHoursCore
import SwiftUI

private let cycleDisclaimer = OHText("※予測は過去の記録に基づく目安であり、医療診断や避妊を目的としたものではありません。", "※ 預測結果是根據過往紀錄推算，僅供參考，不能用於醫療診斷或避孕。")
private let cycleRose = Color(red: 0.88, green: 0.48, blue: 0.60)
private let cycleRoseLight = Color(red: 0.96, green: 0.68, blue: 0.76)

struct CycleSettingsRow: View {
    @Environment(AppModel.self) private var model
    @State private var presented = false

    var body: some View {
        let hidden = model.cycle.isHiddenFromSettings
        if !hidden || model.hasSharedPartnerCycle {
            Button { presented = true } label: {
                HStack {
                    Text(hidden ? OHText("パートナーの周期表示・通知", "另一半的週期顯示與通知") : OHText("周期の記録", "週期紀錄"))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                }
                .font(FoamFont.medium(15))
                .padding(16)
                .background {
                    SoapBubbleSurface(cornerStyle: .roundedRect(22), prominence: .standard,
                                      isTogether: model.isTogetherNow, seed: 3.2, animated: false)
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $presented) { CycleSettingsSheet() }
        }
    }
}

private struct CycleSettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showPartnerOnlyManage = false

    private var shouldShowOnboarding: Bool {
        !model.cycle.isHiddenFromSettings
            && !model.cycle.hasAcknowledgedDisclaimer
            && !showPartnerOnlyManage
    }

    var body: some View {
        if shouldShowOnboarding {
            CycleOnboardingView(
                onFinish: { dismiss() },
                onHideSetting: {
                    model.updateCycle { $0.isHiddenFromSettings = true }
                    if model.cycle.isHiddenFromSettings { dismiss() }
                },
                onOpenPartnerSettings: model.hasSharedPartnerCycle ? { showPartnerOnlyManage = true } : nil
            )
        } else {
            CycleManageSettingsView(showsOwnSection: !model.cycle.isHiddenFromSettings && !showPartnerOnlyManage)
        }
    }
}

private struct CycleOnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let onFinish: () -> Void
    let onHideSetting: () -> Void
    let onOpenPartnerSettings: (() -> Void)?

    @State private var step: Step = .intro
    @State private var cycleLength = 28
    @State private var periodLength = 5
    @State private var includeStart = false
    @State private var startDate = Date.now
    @State private var shareWithPartner = false
    @State private var enableSelfNotification = false

    private enum Step: Int, CaseIterable {
        case intro, defaults, sharing

        var title: String {
            switch self {
            case .intro: OHText("周期の記録", "週期紀錄")
            case .defaults: OHText("だいたいの周期", "大致的週期長度")
            case .sharing: OHText("共有とお知らせ", "分享與通知")
            }
        }
    }

    private var activeDotGradient: LinearGradient {
        LinearGradient(colors: [cycleRoseLight, cycleRose], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var inactiveDotGradient: LinearGradient {
        LinearGradient(colors: [.white.opacity(0.60), .white.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        VStack(spacing: 8) {
            progressHeader
                .padding(.horizontal, 18)
                .padding(.top, 10)

            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 16) {
                        Text(step.title)
                            .font(FoamFont.bold(24, relativeTo: .title2))
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)

                        switch step {
                        case .intro: introStep
                        case .defaults: defaultsStep
                        case .sharing: sharingStep
                        }

                        if let error = model.journalError {
                            Text(error)
                                .font(FoamFont.medium(13))
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: 460)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .defaultScrollAnchor(.top)
                .id(step)
                .transition(.opacity)
            }

            VStack(spacing: 10) {
                switch step {
                case .intro:
                    Button(OHText("次へ", "下一步")) { go(to: .defaults) }
                        .buttonStyle(FoamPrimaryActionStyle())
                    Button(OHText("使わない（設定から非表示にする）", "不使用（從設定中隱藏）"), action: onHideSetting)
                        .font(FoamFont.medium(13.5, relativeTo: .subheadline))
                        .foregroundStyle(FoamTheme.ink.opacity(0.68))
                        .padding(.vertical, 4)
                    if let onOpenPartnerSettings {
                        Button(OHText("パートナーの共有設定だけ見る", "只查看另一半的分享設定"), action: onOpenPartnerSettings)
                            .font(FoamFont.medium(13, relativeTo: .footnote))
                            .foregroundStyle(FoamTheme.ink.opacity(0.62))
                    }
                case .defaults:
                    Button(OHText("次へ", "下一步")) { go(to: .sharing) }
                        .buttonStyle(FoamPrimaryActionStyle())
                case .sharing:
                    Button(OHText("はじめる", "開始使用"), action: completeOnboarding)
                        .buttonStyle(FoamPrimaryActionStyle())
                }
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
        .background {
            ZStack {
                FoamTheme.sky(together: model.isTogetherNow)
                FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true)
            }
            .ignoresSafeArea()
        }
        .font(FoamFont.medium(15))
        .foregroundStyle(FoamTheme.ink)
        .tint(cycleRose)
        .preferredColorScheme(.light)
        .onAppear {
            cycleLength = model.cycle.profile.defaultCycleLengthDays
            periodLength = model.cycle.profile.defaultPeriodLengthDays
            shareWithPartner = model.sharesOwnCycle
            enableSelfNotification = model.cycle.selfNotificationsEnabled
        }
    }

    private var progressHeader: some View {
        HStack(spacing: 8) {
            ForEach(Step.allCases, id: \.self) { item in
                Circle()
                    .fill(item.rawValue <= step.rawValue ? activeDotGradient : inactiveDotGradient)
                    .overlay { Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1) }
                    .frame(width: item == step ? 14 : 10, height: item == step ? 14 : 10)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(OHText("ステップ \(step.rawValue + 1) / \(Step.allCases.count)", "步驟 \(step.rawValue + 1) / \(Step.allCases.count)"))
        .frame(maxWidth: .infinity, minHeight: 44)
        .overlay(alignment: .leading) {
            if step != .intro, let prev = Step(rawValue: step.rawValue - 1) {
                FoamRoundIconButton(accessibilityLabel: OHText("前のステップに戻る", "回到上一步"), action: { go(to: prev) }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 15, weight: .bold))
                }
            }
        }
        .overlay(alignment: .trailing) {
            Button { dismiss() } label: {
                Text(OHText("閉じる", "關閉"))
                    .font(FoamFont.bold(14, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink.opacity(0.76))
                    .padding(.horizontal, 8)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var introStep: some View {
        VStack(spacing: 14) {
            ZStack {
                SoapBubbleSurface(cornerStyle: .capsule, prominence: .vivid, isTogether: model.isTogetherNow, seed: 2.3, animated: false)
                    .frame(width: 82, height: 82)
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(cycleRose)
            }

            VStack(alignment: .leading, spacing: 12) {
                Text(OHText("カレンダーで周期と予定を一緒に見られます。パートナーと共有するかも自分で選べます。", "在行事曆中就能一起查看週期和行程。要不要和另一半分享，由你決定。"))
                    .font(FoamFont.regular(15, relativeTo: .body))
                    .foregroundStyle(FoamTheme.ink.opacity(0.86))
                Divider().opacity(0.45)
                Text(cycleDisclaimer)
                    .font(FoamFont.regular(12.5, relativeTo: .footnote))
                    .foregroundStyle(FoamTheme.ink.opacity(0.68))
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                SoapBubbleSurface(cornerStyle: .roundedRect(27), prominence: .vivid, isTogether: model.isTogetherNow, seed: 1.4, animated: false)
            }
        }
    }

    private var defaultsStep: some View {
        VStack(spacing: 14) {
            Text(OHText("あとからいつでも変えられます", "之後隨時都能更改"))
                .font(FoamFont.regular(14, relativeTo: .subheadline))
                .foregroundStyle(FoamTheme.ink.opacity(0.72))
                .multilineTextAlignment(.center)

            VStack(alignment: .leading, spacing: 16) {
                Stepper(OHText("平均周期　\(cycleLength)日", "平均週期　\(cycleLength) 天"), value: $cycleLength, in: 21...45)
                Divider().opacity(0.4)
                Stepper(OHText("平均生理日数　\(periodLength)日", "平均經期　\(periodLength) 天"), value: $periodLength, in: 2...10)
                Divider().opacity(0.4)
                Toggle(OHText("直近の開始日も記録する", "也記下最近一次經期的開始日"), isOn: $includeStart)
                if includeStart {
                    DatePicker(OHText("直近の生理開始日", "最近一次經期開始日"), selection: $startDate, in: ...Date.now, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: OHText("ja_JP", "zh_Hant_TW")))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                SoapBubbleSurface(cornerStyle: .roundedRect(27), prominence: .vivid, isTogether: model.isTogetherNow, seed: 2.2, animated: false)
            }
        }
    }

    private var sharingStep: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(OHText("共有", "分享"))
                        .font(FoamFont.bold(14.5, relativeTo: .subheadline))
                    Picker(OHText("共有", "分享"), selection: $shareWithPartner) {
                        Text(OHText("自分だけ", "只有自己")).tag(false)
                        Text(OHText("パートナーと共有", "與另一半分享")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .disabled(!model.snapshot.isPaired)

                    if !model.snapshot.isPaired {
                        Text(OHText("ペア連携すると共有できます", "配對後即可分享"))
                            .font(FoamFont.regular(12.5, relativeTo: .footnote))
                            .foregroundStyle(FoamTheme.ink.opacity(0.72))
                    }
                }

                Divider().opacity(0.4)

                Toggle(OHText("予定日の前にお知らせ", "在預計經期前提醒我"), isOn: $enableSelfNotification)

                Divider().opacity(0.4)

                Text(OHText("カレンダーで日付を開くと、一番下から記録できます。", "在行事曆中點選日期，就能在頁面底部新增紀錄。"))
                    .font(FoamFont.regular(13, relativeTo: .footnote))
                    .foregroundStyle(FoamTheme.ink.opacity(0.72))
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                SoapBubbleSurface(cornerStyle: .roundedRect(27), prominence: .vivid, isTogether: model.isTogetherNow, seed: 3.1, animated: false)
            }
        }
    }

    private func go(to next: Step) {
        if reduceMotion {
            step = next
        } else {
            withAnimation(.easeInOut(duration: 0.22)) {
                step = next
            }
        }
    }

    private func completeOnboarding() {
        let wantsShare = shareWithPartner && model.snapshot.isPaired
        model.updateCycle {
            $0.hasAcknowledgedDisclaimer = true
            $0.isTrackingEnabled = true
            $0.profile.defaultCycleLengthDays = cycleLength
            $0.profile.defaultPeriodLengthDays = periodLength
            $0.sharingPairID = wantsShare ? model.snapshot.pairConfiguration?.pairID : nil
            if includeStart {
                $0.profile.startPeriod(on: .init(date: startDate))
            }
        }
        if model.cycle.hasAcknowledgedDisclaimer {
            if enableSelfNotification {
                model.setCycleNotifications(true, partner: false)
            }
            onFinish()
        }
    }
}

private struct CycleManageSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let showsOwnSection: Bool

    @State private var cycleLength = 28
    @State private var periodLength = 5

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if showsOwnSection {
                        ReleaseBubbleCard(title: OHText("自分の記録", "我的紀錄"), isTogether: model.isTogetherNow, seed: 2) {
                            VStack(alignment: .leading, spacing: 14) {
                                Toggle(OHText("周期を記録する", "記錄週期"), isOn: Binding(get: {
                                    model.cycle.isTrackingEnabled
                                }, set: { enable in
                                    model.updateCycle { $0.isTrackingEnabled = enable }
                                }))
                                if model.cycle.isTrackingEnabled {
                                    Stepper(OHText("平均周期　\(cycleLength)日", "平均週期　\(cycleLength) 天"), value: $cycleLength, in: 21...45)
                                    Stepper(OHText("平均生理日数　\(periodLength)日", "平均經期　\(periodLength) 天"), value: $periodLength, in: 2...10)
                                    if let f = model.ownCycleForecast {
                                        Text(OHText("現在の目安　周期 \(f.cycleDays)日・生理 \(f.periodDays)日・ゆらぎ \(f.pmsLeadDays)日前から", "目前預估：週期 \(f.cycleDays) 天、經期 \(f.periodDays) 天，經前症狀從經期前 \(f.pmsLeadDays) 天開始"))
                                            .font(.footnote)
                                            .foregroundStyle(FoamTheme.ink.opacity(0.76))
                                    }
                                }
                            }
                        }

                        if model.ownCycleForecast != nil {
                            ReleaseBubbleCard(title: OHText("共有と通知", "分享與通知"), isTogether: model.isTogetherNow, seed: 3) {
                                VStack(alignment: .leading, spacing: 12) {
                                    Picker(OHText("共有", "分享"), selection: Binding(get: { model.sharesOwnCycle }, set: { share in
                                        model.updateCycle { $0.sharingPairID = share ? model.snapshot.pairConfiguration?.pairID : nil }
                                    })) {
                                        Text(OHText("自分だけ", "只有自己")).tag(false)
                                        Text(OHText("パートナーと共有", "與另一半分享")).tag(true)
                                    }
                                    .disabled(!model.snapshot.isPaired)
                                    if !model.snapshot.isPaired {
                                        Text(OHText("ペア連携すると共有できます", "配對後即可分享"))
                                            .font(.footnote)
                                            .foregroundStyle(FoamTheme.ink.opacity(0.72))
                                    }
                                    Toggle(OHText("予定日の前にお知らせ", "在預計經期前提醒我"), isOn: Binding(get: { model.cycle.selfNotificationsEnabled },
                                        set: { model.setCycleNotifications($0, partner: false) }))
                                }
                            }
                        }
                    }

                    if model.hasSharedPartnerCycle {
                        ReleaseBubbleCard(title: OHText("パートナーからの共有", "另一半分享的週期"), isTogether: model.isTogetherNow, seed: 4) {
                            VStack(alignment: .leading, spacing: 12) {
                                Toggle(OHText("カレンダー・予定ヒントに表示", "在行事曆和行程提示中顯示"), isOn: Binding(get: { model.cycle.showPartnerCycle },
                                    set: { value in model.updateCycle { $0.showPartnerCycle = value } }))
                                Toggle(OHText("気遣いのタイミングを通知", "提醒我適時關心另一半"), isOn: Binding(get: { model.cycle.partnerNotificationsEnabled },
                                    set: { model.setCycleNotifications($0, partner: true) }))
                            }
                        }
                    }

                    VStack(alignment: .center, spacing: 10) {
                        if showsOwnSection && !model.cycle.isTrackingEnabled && !model.cycle.isHiddenFromSettings {
                            Button(OHText("使わない（設定から非表示にする）", "不使用（從設定中隱藏）")) {
                                model.updateCycle { $0.isHiddenFromSettings = true }
                                if model.cycle.isHiddenFromSettings { dismiss() }
                            }
                            .buttonStyle(FoamCardActionStyle(fullWidth: false))
                        }

                        if model.hasPendingCycleShareWithdrawal {
                            Text(OHText("共有解除を同期待ち…", "正在同步停止分享的設定⋯"))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }

                        if model.notificationAuthorizationStatus == .denied,
                           model.cycle.selfNotificationsEnabled || model.cycle.partnerNotificationsEnabled {
                            Text(OHText("iPhone の設定で通知がオフになっています", "iPhone 設定中的通知已關閉"))
                                .font(.footnote)
                                .multilineTextAlignment(.center)
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                Link(OHText("設定を開く", "開啟設定"), destination: url)
                                    .buttonStyle(FoamCardActionStyle(fullWidth: false))
                            }
                        }

                        if let error = model.journalError {
                            Text(error)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .multilineTextAlignment(.center)
                        }

                        Text(cycleDisclaimer)
                            .font(FoamFont.regular(12))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(18)
            }
            .background {
                ZStack {
                    FoamTheme.sky(together: model.isTogetherNow)
                    FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true)
                }
                .ignoresSafeArea()
            }
            .font(FoamFont.medium(15))
            .foregroundStyle(FoamTheme.ink)
            .tint(cycleRose)
            .navigationTitle(showsOwnSection ? OHText("周期の記録", "週期紀錄") : OHText("パートナーからの共有", "另一半分享的週期"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(OHText("閉じる", "關閉")) { dismiss() } }
            .onAppear {
                cycleLength = model.cycle.profile.defaultCycleLengthDays
                periodLength = model.cycle.profile.defaultPeriodLengthDays
            }
            .onChange(of: cycleLength) { _, value in
                if model.ownCycleForecast != nil { model.updateCycle { $0.profile.defaultCycleLengthDays = value } }
            }
            .onChange(of: periodLength) { _, value in
                if model.ownCycleForecast != nil { model.updateCycle { $0.profile.defaultPeriodLengthDays = value } }
            }
        }
    }
}
