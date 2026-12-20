import CoreBluetooth
import OurHoursCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var referenceDate = Date.now
    @AppStorage("ourhours.recap.dismissedPeriodIDs.v1") private var dismissedPeriods = ""
    @State private var presentingRecapPeriod: CoupleRecapPeriod?

    private var dismissedPeriodIDs: Set<String> {
        Set(dismissedPeriods.split(separator: ",").map(String.init))
    }

    let onPair: () -> Void
    let onBurst: () -> Void
    let onOpenUnknownEnd: (ResolvedEncounter) -> Void

    var body: some View {
        let unknownEnds = model.resolvedEncounters.filter { $0.status == .unknownEnd }
        let latestUnknownEnd = unknownEnds.last

        ZStack {
            HomeParticleDecorView(
                decor: model.homeDecorLoadout.particle,
                isTogether: model.isTogetherNow
            )
            .ignoresSafeArea()

            VStack {
                HomeSkyMotifDecorView(
                    decor: model.homeDecorLoadout.skyMotif,
                    isTogether: model.isTogetherNow
                )
                .frame(height: 155)
                Spacer(minLength: 0)
            }
            .ignoresSafeArea(edges: .bottom)

            VStack {
                Spacer(minLength: 50)
                if let start = model.activeSessionStartDate {
                    TimelineView(.periodic(from: .now, by: 1)) { tick in
                        let s = max(0, Int(tick.date.timeIntervalSince(start)))
                        VStack(spacing: 10) {
                            Text(
                                s < 3600
                                    ? String(format: "%d:%02d", s / 60, s % 60)
                                    : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                            )
                            .font(FoamFont.bold(72, relativeTo: .largeTitle))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.68)
                            Text(model.togetherStatusTitle)
                                .font(FoamFont.bold(15, relativeTo: .subheadline))
                                .multilineTextAlignment(.center)
                                .foamCloudSurface(isTogether: true, compact: true)
                            if let days = model.daysTogetherCount(asOf: tick.date) {
                                Text(OHText("付き合って \(days)日目", "交往第 \(days) 天"))
                                    .font(FoamFont.bold(13.5, relativeTo: .caption))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.76))
                            }
                            if !model.homeDecorLoadout.titleBadge.isNone {
                                HomeTitleBadgeView(
                                    badge: model.homeDecorLoadout.titleBadge,
                                    isTogether: true
                                )
                            }
                        }
                    }
                    .zIndex(1)
                }
                Spacer()
                FoamMascotView(
                    isTogether: model.isTogetherNow,
                    isPaired: model.snapshot.isPaired,
                    localColor: model.localBubbleColor,
                    localExpression: model.localBubbleExpression,
                    localExpressionRotation: model.localBubbleExpressionRotation,
                    localDecorations: model.localBubbleDecorations,
                    partnerColor: model.partnerBubbleColor,
                    partnerExpression: model.partnerBubbleExpression,
                    partnerExpressionRotation: model.partnerBubbleExpressionRotation,
                    partnerDecorations: model.partnerBubbleDecorations,
                    activeSessionStartDate: model.activeSessionStartDate,
                    onTapBurst: onBurst,
                    onSecretPop: { model.recordSecretBubblePop() }
                )
                .background {
                    HomeAuraDecorView(
                        decor: model.homeDecorLoadout.aura,
                        isTogether: model.isTogetherNow
                    )
                    .frame(width: 310, height: 240)
                    .allowsHitTesting(false)
                }
                .zIndex(0)
                Spacer()
                if model.isTogetherNow {
                    if let pending = latestUnknownEnd {
                        Button { onOpenUnknownEnd(pending) } label: {
                            Label(OHText("終了不明の記録を確認（\(unknownEnds.count)件）", "查看結束時間不明的紀錄（\(unknownEnds.count) 筆）"), systemImage: "exclamationmark.circle")
                        }
                        .font(FoamFont.bold(14))
                        .foamButtonSurface()
                        .padding(.bottom, 10)
                        .zIndex(1)
                    }
                } else {
                    VStack(spacing: 12) {
                        if !model.homeDecorLoadout.titleBadge.isNone {
                            HomeTitleBadgeView(
                                badge: model.homeDecorLoadout.titleBadge,
                                isTogether: false
                            )
                        }
                        if !model.snapshot.isPaired {
                            if let days = model.daysTogetherCount(asOf: referenceDate) {
                                Text(OHText("付き合って \(days)日目", "交往第 \(days) 天"))
                                    .font(FoamFont.bold(13.5, relativeTo: .caption))
                                    .foregroundStyle(FoamTheme.warmAccent)
                                    .foamCloudSurface(isTogether: false, compact: true)
                            }
                            Button(OHText("ペアを設定してはじめる", "配對並開始使用"), action: onPair)
                                .font(FoamFont.bold(16))
                                .foamButtonSurface()
                        } else {
                            VStack(spacing: 4) {
                                if let days = model.daysTogetherCount(asOf: referenceDate) {
                                    Text(OHText("付き合って \(days)日目", "交往第 \(days) 天"))
                                        .font(FoamFont.bold(13.5, relativeTo: .caption))
                                        .foregroundStyle(FoamTheme.warmAccent)
                                }
                                Text(OHText("今月 \(model.metDayCount(forMonth: referenceDate))日 · \(FoamTheme.duration(model.monthlyRecordedSeconds(forMonth: referenceDate)))", "本月 \(model.metDayCount(forMonth: referenceDate)) 天 · \(FoamTheme.duration(model.monthlyRecordedSeconds(forMonth: referenceDate)))"))
                                    .font(FoamFont.bold(16))
                                Text("累計 \(FoamTheme.duration(model.lifetimeRecordedSeconds()))")
                                    .font(FoamFont.medium(13, relativeTo: .caption))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.76))
                            }
                            .foamCloudSurface(isTogether: false)
                        }
                        if CBManager.authorization == .denied || CBManager.authorization == .restricted
                            || model.snapshot.centralState == "unauthorized" || model.snapshot.peripheralState == "unauthorized" {
                            Label(OHText("自動記録にはBluetoothの許可が必要です", "自動記錄需要藍牙權限"), systemImage: "exclamationmark.triangle")
                                .font(FoamFont.bold(13))
                            Button(OHText("設定を開く", "開啟設定")) {
                                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                            }
                            .font(FoamFont.bold(14))
                            .foamButtonSurface()
                        }
                        if let pending = latestUnknownEnd {
                            Button { onOpenUnknownEnd(pending) } label: {
                                Label(OHText("終了不明の記録を確認（\(unknownEnds.count)件）", "查看結束時間不明的紀錄（\(unknownEnds.count) 筆）"), systemImage: "exclamationmark.circle")
                            }
                            .font(FoamFont.bold(14))
                            .foamButtonSurface()
                        }
                        if let error = model.journalError {
                            Text(error).font(FoamFont.regular(12, relativeTo: .caption))
                        }
                    }
                    .padding(.bottom, 10)
                    .zIndex(1)
                }
            }
            .padding(.horizontal)
        }
        .safeAreaInset(edge: .top) {
            if let period = model.homeArrivalRecapPeriod(dismissedIDs: dismissedPeriodIDs, now: referenceDate) {
                HStack(spacing: 6) {
                    Button {
                        if model.isPlusActive {
                            presentingRecapPeriod = period
                        } else {
                            model.activePaywallTrigger = .recap
                        }
                    } label: {
                        HStack {
                            Image(systemName: "sparkles")
                            Text(OHText("\(period.subtitle)ができました", "\(period.subtitle)已準備好囉"))
                            Spacer(minLength: 0)
                            Text(model.isPlusActive ? OHText("見る", "查看") : OHText("Plusで見る", "用 Plus 查看"))
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    Button {
                        dismissedPeriods = dismissedPeriodIDs.union([period.id]).sorted().joined(separator: ",")
                    } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(OHText("レポートのお知らせを閉じる", "關閉回顧通知"))
                }
                .buttonStyle(.plain)
                .font(FoamFont.bold(13, relativeTo: .subheadline))
                .padding(.leading, 14)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 20))
                .padding(.top, 60)
                .padding(.horizontal)
            }
        }
        .fullScreenCover(item: $presentingRecapPeriod) {
            CoupleRecapView(initialPeriod: $0)
                .environment(model)
        }
        .onAppear { referenceDate = .now }
        .onChange(of: scenePhase) {
            if scenePhase == .active { referenceDate = .now }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            referenceDate = .now
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            referenceDate = .now
        }
        .task(id: model.isTogetherNow) {
            guard model.isTogetherNow else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                model.evaluateBubbleUnlocks(asOf: .now, allowNotification: true)
            }
        }
    }
}
