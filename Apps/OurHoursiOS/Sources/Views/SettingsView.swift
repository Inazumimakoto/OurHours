import OurHoursCore
import OurHoursWidgetShared
import PhotosUI
import SwiftUI
import UIKit
@preconcurrency import UserNotifications

struct SettingsView: View {
    var onReplayOnboarding: (() -> Void)? = nil
    #if DEBUG
    var activeDebugPreset: DebugPreviewPreset? = nil
    var onSelectDebugPreset: ((DebugPreviewPreset?) -> Void)? = nil
    var onReplayLaunchAnimation: (() -> Void)? = nil
    #endif

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showPairing = false
    @State private var showBubbleCustomizer = false
    @State private var confirmUnpair = false
    @State private var versionTapCount = 0
    @State private var lastVersionTapAt = Date.distantPast
    @State private var showDiagnosticsSheet = false
    @State private var selectedAvatarItem: PhotosPickerItem?
    @State private var avatarEditSource: AvatarEditSource?
    @State private var paywallTrigger: PlusPaywallTrigger?
    #if DEBUG
    @State private var confirmClear = false
    #endif

    private var appVersionLabel: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        let state = model.snapshot
        ZStack {
            FoamTheme.sky(together: model.isTogetherNow)
                .ignoresSafeArea()
            FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                ScrollView {
                    VStack(spacing: 16) {
                        releasePlusSection
                        releasePairingSection
                        releaseProfileSection
                        CycleSettingsRow()
                        releaseRecordingAndSyncSection(state: state)
                        releaseSupportSection
                        releaseVersionRow
                        if state.isPaired {
                            Button(OHText("ペア連携を解除（機種変更・再設定）", "解除配對（更換手機或重新設定）"), role: .destructive) {
                                confirmUnpair = true
                            }
                            .font(FoamFont.medium(12.5, relativeTo: .caption))
                            .foregroundStyle(Color.red.opacity(0.65))
                            .padding(.top, 2)
                            .padding(.bottom, 4)
                            .confirmationDialog(OHText("ペア連携を解除しますか？", "要解除配對嗎？"), isPresented: $confirmUnpair, titleVisibility: .visible) {
                                Button(OHText("解除する", "解除配對"), role: .destructive) { model.unpair() }
                                Button(OHText("キャンセル", "取消"), role: .cancel) {}
                            } message: {
                                Text(OHText("この端末での今後の認証と自動記録を直ちに停止します。双方の端末に保存済みのログは残ります。機種変更時は新しいiPhoneで新規の招待を作り、相手と再設定してください。再設定後、旧端末の鍵では認証できません。", "此裝置會立即停止驗證和自動記錄。雙方裝置上已儲存的紀錄都會保留。更換手機時，請用新 iPhone 建立邀請，和另一半重新配對。重新配對後，舊裝置的金鑰將無法通過驗證。"))
                            }
                        }
                        #if DEBUG
                        if ScreenshotScene.current == nil {
                            debugSection(state: state)
                        }
                        #endif
                        if model.cycle.isHiddenFromSettings {
                            Button(OHText("非表示にした設定を表示（周期の記録）", "顯示已隱藏的設定（週期紀錄）")) {
                                model.updateCycle { $0.isHiddenFromSettings = false }
                            }
                            .font(FoamFont.medium(12)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                    .padding(.bottom, 34)
                }
            }
        }
        .font(FoamFont.medium(16))
        .foregroundStyle(FoamTheme.ink)
        .preferredColorScheme(.light)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showPairing) { PairingView() }
        .sheet(isPresented: $showBubbleCustomizer) {
            BubbleCustomizerView()
                .environment(model)
        }
        .sheet(isPresented: $showDiagnosticsSheet) {
            NavigationStack {
                LogsView(showsCloseButton: true)
            }
            .environment(model)
            .font(FoamFont.medium(16))
        }
        .fullScreenCover(item: $avatarEditSource) { source in
            AvatarCropEditorSheet(sourceImage: source.image) { croppedJPEGData in
                _ = model.setLocalAvatar(croppedJPEGData: croppedJPEGData)
            }
        }
        .plusPaywallCover(item: $paywallTrigger)
        .onDisappear {
            model.plusManager.clearFeedback()
        }
    }

    private var pairingStatusLabel: String {
        let name = model.partnerNickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            return model.isTogetherNow ? OHText("いま一緒にいるよ", "現在在一起喔") : OHText("ペア連携中", "已配對")
        }
        return model.isTogetherNow ? OHText("\(name)と今一緒にいるよ", "現在和\(name)在一起喔") : OHText("\(name)とペア連携中", "已和\(name)配對")
    }

    private var releaseProfileSection: some View {
        ReleaseBubbleCard(title: OHText("プロフィールと記念日", "個人資料與紀念日"), isTogether: model.isTogetherNow, seed: 2.1) {
            VStack(alignment: .leading, spacing: 12) {
                Text(OHText("プロフィールアイコン", "大頭貼"))
                    .font(FoamFont.bold(15, relativeTo: .subheadline))
                let hasLocalAvatar = model.localAvatarImage != nil
                HStack(spacing: 12) {
                    UserAvatarView(
                        image: model.localAvatarImage,
                        bubbleColor: model.localBubbleColor,
                        size: 54
                    )
                    PhotosPicker(selection: $selectedAvatarItem, matching: .images) {
                        Text(hasLocalAvatar ? OHText("アイコンを変更", "更換大頭貼") : OHText("アイコンを選ぶ", "選擇大頭貼"))
                    }
                    .buttonStyle(FoamCardActionStyle(fullWidth: false))

                    if hasLocalAvatar {
                        Button(OHText("削除", "刪除"), role: .destructive) {
                            model.clearLocalAvatar()
                        }
                        .font(FoamFont.bold(13, relativeTo: .caption))
                        .foregroundStyle(Color.red.opacity(0.75))
                        .frame(minHeight: 44)
                    }
                    Spacer(minLength: 0)
                }
                .onChange(of: selectedAvatarItem) { _, item in
                    guard let item else { return }
                    Task {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let normalized = PhotoMetadataProcessor.loadNormalizedImage(from: data) {
                            avatarEditSource = AvatarEditSource(image: normalized)
                        }
                        selectedAvatarItem = nil
                    }
                }

                Divider()
                Text(OHText("自分のシャボン玉", "我的泡泡"))
                    .font(FoamFont.bold(15, relativeTo: .subheadline))
                let bubbleProgress = model.bubbleUnlockProgress()
                let unlockedColors = BubbleColorTheme.allCases.filter {
                    bubbleProgress.isUnlocked(BubbleUnlockCatalog.requirement(for: $0))
                }
                let unlockedRewardCount = bubbleProgress.unlockedNonStarterItems.count
                let totalRewardCount = BubbleUnlockCatalog.nonStarterItems.count
                BubbleColorSwatches(
                    selection: model.localBubbleColor,
                    colors: unlockedColors,
                    onSelect: model.setLocalBubbleColor
                )

                Button {
                    showBubbleCustomizer = true
                } label: {
                    HStack(spacing: 8) {
                        Text(OHText("シャボン玉をきせかえ（表情・色・デコ）", "裝扮泡泡（表情、顏色、配件）"))
                            .font(FoamFont.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        if !model.unseenUnlockedItemIDs.isEmpty {
                            Circle()
                                .fill(FoamTheme.warmAccent)
                                .frame(width: 8, height: 8)
                        }
                        Text("\(unlockedRewardCount)/\(totalRewardCount)")
                            .font(FoamFont.bold(12, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.warmAccent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.white.opacity(0.84), in: Capsule())
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(FoamTheme.ink.opacity(0.45))
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider()
                OptionalProfileDateRow(
                    title: OHText("自分の誕生日", "我的生日"),
                    showsTodayButton: false,
                    date: Binding(get: { model.localBirthday }, set: { model.setLocalBirthday($0) })
                )

                Divider()
                OptionalProfileDateRow(
                    title: OHText("記念日", "紀念日"),
                    date: Binding(get: { model.anniversaryDate }, set: { model.setAnniversaryDate($0) })
                )

                Divider()
                calendarMarkSettingsLink
            }
        }
    }

    private var calendarMarkSettingsLink: some View {
        let anniversary = model.anniversaryMarkStyle
        let mine = model.myBirthdayMarkStyle
        let partner = model.partnerBirthdayMarkStyle

        return NavigationLink {
            CalendarMarkSettingsView()
        } label: {
            HStack(spacing: 8) {
                Text(OHText("カレンダーの印", "行事曆標記"))
                    .font(FoamFont.bold(15, relativeTo: .subheadline))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                HStack(spacing: 6) {
                    CalendarMarkIcon(symbolName: anniversary.symbolName, tint: anniversary.tintColor)
                    CalendarMarkIcon(symbolName: mine.symbolName, tint: mine.tintColor(for: model.localBubbleColor))
                    CalendarMarkIcon(symbolName: partner.symbolName, tint: partner.tintColor(for: model.partnerBubbleColor))
                }
                .font(.system(size: 13, weight: .bold))
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(FoamTheme.ink.opacity(0.45))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(OHText("記念日 \(anniversary.displayName)、自分の誕生日 \(mine.displayName)、相手の誕生日 \(partner.displayName)", "紀念日\(anniversary.displayName)、我的生日\(mine.displayName)、另一半的生日\(partner.displayName)"))
    }

    // MARK: - Top Navigation

    #if DEBUG
    private var debugPlusToggleBinding: Binding<Bool> {
        Binding(
            get: {
                switch model.plusManager.debugOverride {
                case .forcePlus, .forcePartnerShared:
                    true
                case .automatic, .forceFree:
                    false
                }
            },
            set: { isOn in
                model.plusManager.debugOverride = isOn ? .forcePlus : .automatic
            }
        )
    }
    #endif

    private var topBar: some View {
        ZStack {
            Text("設定")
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

    // MARK: - Region 1: Release Settings UI

    private var releasePlusSection: some View {
        let status = model.resolvedPlusStatus
        let plusManager = model.plusManager
        let showPartnerSharingPill = status.isPlus && model.snapshot.isPaired && !model.isPartnerSharingPlus

        return ReleaseBubbleCard(title: "OurHours Plus", isTogether: model.isTogetherNow, seed: 0.9) {
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 8) {
                        plusStatusBadge(for: status.source)
                        Spacer(minLength: 4)
                        if showPartnerSharingPill {
                            partnerSharingStatusPill
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        plusStatusBadge(for: status.source)
                        if showPartnerSharingPill {
                            partnerSharingStatusPill
                        }
                    }
                }

                Text(plusStatusSubtitle(for: status.source, plusManager: plusManager))
                    .font(FoamFont.regular(13, relativeTo: .footnote))
                    .foregroundStyle(FoamTheme.ink.opacity(0.74))
                    .fixedSize(horizontal: false, vertical: true)

                if status.hasRedundantSubscriptionWithLifetime {
                    Divider().overlay(FoamTheme.ink.opacity(0.08))
                    VStack(alignment: .leading, spacing: 8) {
                        Label(OHText("買い切り所有中ですが、サブスクが自動更新のままです", "已買斷，但訂閱仍會自動續訂"), systemImage: "exclamationmark.triangle.fill")
                            .font(FoamFont.bold(12.5, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.warmAccent)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(OHText("サブスクリプションを管理", "管理訂閱")) {
                            Task { await plusManager.showManageSubscriptions() }
                        }
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                        .disabled(plusManager.isOperationInFlight)
                    }
                } else if status.hasUnverifiedSubscriptionWithLifetime {
                    Divider().overlay(FoamTheme.ink.opacity(0.08))
                    VStack(alignment: .leading, spacing: 8) {
                        Label(OHText("過去のサブスク自動更新状況を確認中です", "正在確認先前訂閱的自動續訂狀態"), systemImage: "info.circle.fill")
                            .font(FoamFont.bold(12.5, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.74))
                            .fixedSize(horizontal: false, vertical: true)
                        Button(OHText("サブスク契約を確認", "查看訂閱狀態")) {
                            Task { await plusManager.showManageSubscriptions() }
                        }
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                        .disabled(plusManager.isOperationInFlight)
                    }
                }

                if let banner = plusManager.statusBannerMessage {
                    Text(banner)
                        .font(FoamFont.bold(12, relativeTo: .caption))
                        .foregroundStyle(Color(red: 0.13, green: 0.36, blue: 0.31))
                        .fixedSize(horizontal: false, vertical: true)
                } else if let error = plusManager.errorMessage {
                    Text(error)
                        .font(FoamFont.medium(12, relativeTo: .caption))
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }

                plusSectionActions(status: status, plusManager: plusManager)

                #if DEBUG
                Divider().overlay(FoamTheme.ink.opacity(0.08))
                Toggle(isOn: debugPlusToggleBinding) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OHText("デバッグ用：課金（Plus）ON", "偵錯：啟用 Plus"))
                            .font(FoamFont.bold(13.5, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink)
                        Text(OHText("ON でレポート・ウィジェット・動画・きせかえを即時確認（現在: \(plusManager.debugOverride.displayName)）", "開啟後即可測試回顧、小工具、影片與裝扮（目前：\(plusManager.debugOverride.displayName)）"))
                            .font(FoamFont.regular(11.5, relativeTo: .caption2))
                            .foregroundStyle(FoamTheme.ink.opacity(0.66))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(FoamTheme.warmAccent)
                #endif
            }
        }
    }

    private var partnerSharingStatusPill: some View {
        Text(OHText("パートナーと共有中", "正在和另一半共享"))
            .font(FoamFont.bold(11.5, relativeTo: .caption2))
            .foregroundStyle(Color(red: 0.13, green: 0.36, blue: 0.31))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color(red: 0.72, green: 0.92, blue: 0.84).opacity(0.75), in: Capsule())
    }

    @ViewBuilder
    private func plusSectionActions(
        status: ResolvedPlusStatus,
        plusManager: StoreKitEntitlementManager
    ) -> some View {
        switch status.source {
        case .free:
            let primary = Button(OHText("OurHours Plus を見る", "查看 OurHours Plus")) {
                paywallTrigger = .settings
            }
            .buttonStyle(FoamCardActionStyle(fullWidth: false))

            let restore = Button {
                Task { await plusManager.restorePurchases() }
            } label: {
                if plusManager.isRestoring {
                    ProgressView().controlSize(.small)
                } else {
                    Text(OHText("購入を復元", "回復購買項目"))
                }
            }
            .font(FoamFont.bold(13.5, relativeTo: .subheadline))
            .foregroundStyle(FoamTheme.ink.opacity(0.76))
            .frame(minHeight: 44)
            .padding(.horizontal, 8)
            .disabled(plusManager.isOperationInFlight)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    primary
                    restore
                }
                VStack(alignment: .leading, spacing: 6) {
                    primary
                    restore
                }
            }

        case .ownSubscription:
            let manage = Button(OHText("サブスクを管理", "管理訂閱")) {
                Task { await plusManager.showManageSubscriptions() }
            }
            .buttonStyle(FoamCardActionStyle(fullWidth: false))
            .disabled(plusManager.isOperationInFlight)

            let viewPlans = Button(OHText("プランを見る", "查看方案")) {
                paywallTrigger = .settings
            }
            .font(FoamFont.bold(13.5, relativeTo: .subheadline))
            .foregroundStyle(FoamTheme.ink.opacity(0.76))
            .frame(minHeight: 44)
            .padding(.horizontal, 8)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    manage
                    viewPlans
                }
                VStack(alignment: .leading, spacing: 6) {
                    manage
                    viewPlans
                }
            }

        case .ownLifetime, .partnerShared, .debugOverride:
            Button(OHText("特典・プランを確認", "查看權益與方案")) {
                paywallTrigger = .settings
            }
            .buttonStyle(FoamCardActionStyle(fullWidth: false))
        }
    }

    private func plusStatusBadge(for source: PlusAccessSource) -> some View {
        let (title, isActive): (String, Bool) = switch source {
        case .free: (OHText("無料プラン", "免費方案"), false)
        case .ownLifetime: (OHText("買い切り（有効）", "已買斷（有效）"), true)
        case let .ownSubscription(kind, _, isInTrial, _):
            (kind == .yearly
                ? (isInTrial ? OHText("年間プラン（トライアル中）", "年繳方案（試用中）") : OHText("年間プラン（有効）", "年繳方案（有效）"))
                : OHText("月間プラン（有効）", "月繳方案（有效）"), true)
        case .partnerShared: (OHText("パートナーと共有中（有効）", "與另一半共享中（有效）"), true)
        case .debugOverride: (OHText("DEBUG 強制有効", "DEBUG 強制啟用"), true)
        }

        return Label(title, systemImage: isActive ? "sparkles" : "lock.open")
            .font(FoamFont.bold(12.5, relativeTo: .caption))
            .foregroundStyle(isActive ? FoamTheme.warmAccent : FoamTheme.ink.opacity(0.82))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                Capsule()
                    .fill(isActive ? FoamTheme.cream.opacity(0.95) : Color.white.opacity(0.72))
            )
    }

    private func plusStatusSubtitle(
        for source: PlusAccessSource,
        plusManager: StoreKitEntitlementManager
    ) -> String {
        switch source {
        case .free:
            if plusManager.isEligibleForYearlyIntroOffer {
                return OHText("1人の購入でペアのふたりとも使えます。年間プランなら\(plusManager.yearlyTrialDays)日間無料でお試し可能。", "一人購買，配對的兩人都能使用。年繳方案可免費試用 \(plusManager.yearlyTrialDays) 天。")
            }
            return OHText("1人の購入でペアのふたりとも使えます。年間プラン・買い切り・月間プランから選べます。", "一人購買，配對的兩人都能使用。可選擇年繳方案、買斷或月繳方案。")
        case .ownLifetime:
            return OHText("買い切りプランが有効です。追加料金なしでずっとお使いいただけます。", "買斷方案已生效，可永久使用，無須額外付費。")
        case let .ownSubscription(_, expiresAt, isInTrial, willAutoRenew):
            let dateText = expiresAt.map { $0.formatted(date: .long, time: .omitted) } ?? OHText("未定", "待定")
            if isInTrial {
                if willAutoRenew == false {
                    return OHText("無料トライアル期間中です（\(dateText) まで・自動更新オフ）。", "免費試用至 \(dateText)（已關閉自動續訂）。")
                }
                return OHText("無料トライアル期間中です（\(dateText) まで）。", "免費試用至 \(dateText)。")
            }
            switch willAutoRenew {
            case true:
                return OHText("次回更新日: \(dateText)", "下次續訂日期：\(dateText)")
            case false:
                return OHText("自動更新はオフです（\(dateText) まで利用可能）。", "已關閉自動續訂（可使用至 \(dateText)）。")
            case nil:
                return OHText("有効期限: \(dateText)（更新状況確認中）", "有效期限：\(dateText)（正在確認續訂狀態）")
            }
        case let .partnerShared(kind, _):
            let kindLabel = switch kind {
            case .lifetime: OHText("買い切り", "買斷")
            case .yearly: OHText("年間プラン", "年繳方案")
            case .monthly: OHText("月間プラン", "月繳方案")
            }
            return OHText("パートナーが\(kindLabel)を利用中のため、追加購入なしで全機能が使えます。", "另一半正在使用\(kindLabel)，你也可以使用所有功能，無須另外購買。")
        case .debugOverride:
            return OHText("デバッグ設定により OurHours Plus を一時的に有効化しています。", "已透過偵錯設定暫時啟用 OurHours Plus。")
        }
    }

    private var releasePairingSection: some View {
        ReleaseBubbleCard(title: OHText("ペア", "配對"), isTogether: model.isTogetherNow, seed: 1.4) {
            if let pair = model.snapshot.pairConfiguration {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .center, spacing: 10) {
                        Text(pairingStatusLabel)
                            .font(FoamFont.bold(12.5, relativeTo: .caption))
                            .foregroundStyle(model.isTogetherNow ? FoamTheme.warmAccent : FoamTheme.ink)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(
                                Capsule()
                                    .fill(model.isTogetherNow ? FoamTheme.cream.opacity(0.92) : Color.white.opacity(0.68))
                            )
                        Spacer(minLength: 8)
                        Text("累計 \(FoamTheme.duration(model.lifetimeRecordedSeconds()))")
                            .font(FoamFont.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink)
                    }

                    Text(OHText("\(pair.createdAt.formatted(date: .long, time: .omitted)) から記録中", "自 \(pair.createdAt.formatted(date: .long, time: .omitted)) 起開始記錄"))
                        .font(FoamFont.regular(12.5, relativeTo: .caption))
                        .foregroundStyle(FoamTheme.ink.opacity(0.64))

                    Divider().overlay(FoamTheme.ink.opacity(0.08))

                    NavigationLink {
                        PartnerNicknameEditView()
                    } label: {
                        HStack(spacing: 8) {
                            Text(OHText("相手の呼び方", "另一半的暱稱"))
                                .font(FoamFont.bold(15, relativeTo: .subheadline))
                                .foregroundStyle(FoamTheme.ink)
                            Spacer(minLength: 8)
                            Text(model.partnerNickname.isEmpty ? OHText("未設定", "尚未設定") : model.partnerNickname)
                                .font(FoamFont.regular(14, relativeTo: .subheadline))
                                .foregroundStyle(FoamTheme.ink.opacity(0.68))
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(FoamTheme.ink.opacity(0.45))
                        }
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if pair.localRole == .partnerA {
                        Button(OHText("招待QRコードを表示", "顯示邀請 QR Code")) { showPairing = true }
                            .buttonStyle(FoamCardActionStyle(fullWidth: false))
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(OHText("パートナーとペア設定すると、一緒にいた時間を自動で残せます", "與另一半配對後，就能自動記錄兩人的相處時間"))
                        .font(FoamFont.regular(13.5, relativeTo: .footnote))
                        .foregroundStyle(FoamTheme.ink.opacity(0.74))
                    Button(OHText("ペアを設定する", "開始配對")) { showPairing = true }
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                }
            }
        }
    }

    @ViewBuilder
    private func releaseRecordingAndSyncSection(state: EngineSnapshot) -> some View {
        let isAnySyncing = model.isHistorySyncing || model.isLocationSyncing

        ReleaseBubbleCard(title: OHText("自動記録と同期", "自動記錄與同步"), isTogether: model.isTogetherNow, seed: 2.8) {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: Binding(
                    get: { model.isAutoRecordingEnabled },
                    set: { model.setAutoRecordingEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OHText("自動記録", "自動記錄"))
                            .font(FoamFont.bold(15.5, relativeTo: .body))
                        Text(OHText("近くにいる時間を自動で記録します", "自動記錄兩人在彼此身邊的時間"))
                            .font(FoamFont.regular(12.5, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.64))
                    }
                }
                .toggleStyle(SoapBubbleToggleStyle(isTogether: model.isTogetherNow, seed: 1.3))

                Divider().overlay(FoamTheme.ink.opacity(0.08))

                Toggle(isOn: Binding(
                    get: { model.locationMonitor.isEnabled },
                    set: { enabled in
                        if enabled {
                            model.locationMonitor.enableAndRequestAuthorization()
                            Task { await model.syncLocationNow(requestFreshFix: true) }
                        } else {
                            model.locationMonitor.disable()
                        }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OHText("位置情報で精度を上げる", "使用位置資訊提高準確度"))
                            .font(FoamFont.bold(15.5, relativeTo: .body))
                        Text(OHText("下の「常に」を選ぶと記録の取りこぼしを防げます", "在下方選擇「永遠」可減少漏記"))
                            .font(FoamFont.regular(12.5, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.64))
                    }
                }
                .toggleStyle(SoapBubbleToggleStyle(isTogether: model.isTogetherNow, seed: 2.9))

                if state.centralState == "unauthorized" || state.peripheralState == "unauthorized" {
                    Divider().overlay(FoamTheme.ink.opacity(0.08))
                    VStack(alignment: .leading, spacing: 8) {
                        Label(OHText("自動記録にはBluetoothの許可が必要です", "自動記錄需要藍牙權限"), systemImage: "exclamationmark.triangle.fill")
                            .font(FoamFont.bold(13, relativeTo: .caption))
                            .foregroundStyle(.red)
                        Button(OHText("設定を開く", "開啟設定")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                    }
                }

                if model.locationMonitor.needsSettingsGuidance {
                    Divider().overlay(FoamTheme.ink.opacity(0.08))
                    VStack(alignment: .leading, spacing: 8) {
                        Label(OHText("位置情報の許可を「常に」にすると精度が上がります", "將位置權限設為「永遠」可提高準確度"), systemImage: "location.slash")
                            .font(FoamFont.bold(13, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.warmAccent)
                        Button(OHText("設定を開く", "開啟設定")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                    }
                }

                Divider().overlay(FoamTheme.ink.opacity(0.08))

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OHText("ミッション達成通知", "任務完成通知"))
                            .font(FoamFont.bold(15.5, relativeTo: .body))
                        Text(notificationSettingSubtitle(model.notificationAuthorizationStatus))
                            .font(FoamFont.regular(12.5, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.64))
                    }
                    Spacer(minLength: 8)
                    switch model.notificationAuthorizationStatus {
                    case .authorized, .provisional, .ephemeral:
                        Label(OHText("通知オン", "通知已開啟"), systemImage: "checkmark.circle.fill")
                            .font(FoamFont.bold(12.5, relativeTo: .caption))
                            .foregroundStyle(Color(red: 0.13, green: 0.36, blue: 0.31))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(red: 0.72, green: 0.92, blue: 0.84), in: Capsule())
                    case .denied:
                        Button(OHText("設定を開く", "開啟設定")) {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                openURL(url)
                            }
                        }
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                    default:
                        Button(OHText("オンにする", "開啟")) {
                            model.requestNotificationPermission()
                        }
                        .buttonStyle(FoamCardActionStyle(fullWidth: false))
                    }
                }

                Divider().overlay(FoamTheme.ink.opacity(0.08))

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OHText("ふたりで同期", "與另一半同步"))
                            .font(FoamFont.bold(15.5, relativeTo: .body))
                        Text(releaseSyncLabel(isPaired: state.isPaired, isAnySyncing: isAnySyncing))
                            .font(FoamFont.regular(12.5, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.64))
                    }
                    Spacer(minLength: 8)
                    Button(OHText("今すぐ同期", "立即同步")) {
                        Task {
                            await model.syncSharedHistoryNow()
                            if model.locationMonitor.isEnabled {
                                await model.syncLocationNow(requestFreshFix: true)
                            }
                        }
                    }
                    .buttonStyle(FoamCardActionStyle(fullWidth: false))
                    .disabled(isAnySyncing || !state.isPaired)
                    .opacity((isAnySyncing || !state.isPaired) ? 0.5 : 1)
                }
            }
        }
    }

    private func releaseSyncLabel(isPaired: Bool, isAnySyncing: Bool) -> String {
        if isAnySyncing { return OHText("同期中…", "同步中…") }
        switch model.historySyncState {
        case .idle:
            return isPaired ? OHText("記録やメモを揃えます", "同步兩人的紀錄與筆記") : OHText("ペア設定後に使えます", "配對後即可使用")
        case .syncing:
            return OHText("同期中…", "同步中…")
        case let .synced(date, _):
            return OHText("\(date.formatted(date: .omitted, time: .shortened)) に同期済み", "已於 \(date.formatted(date: .omitted, time: .shortened)) 同步")
        case .unavailable, .failed:
            return OHText("あとで自動で同期します", "稍後會自動同步")
        }
    }

    private func notificationSettingSubtitle(_ status: UNAuthorizationStatus) -> String {
        switch status {
        case .authorized, .provisional, .ephemeral:
            return OHText("ミッション達成時に通知でお知らせします", "完成任務時會收到通知")
        case .denied:
            return OHText("設定アプリから通知を許可すると受け取れます", "請前往「設定」允許通知，即可收到提醒")
        default:
            return OHText("達成したミッションを通知でお知らせします", "完成任務時會收到通知")
        }
    }

    private var releaseSupportSection: some View {
        ReleaseBubbleCard(title: OHText("サポート・規約", "支援與條款"), isTogether: model.isTogetherNow, seed: 3.5) {
            VStack(alignment: .leading, spacing: 4) {
                if let onReplayOnboarding {
                    Button(action: onReplayOnboarding) {
                        HStack(spacing: 8) {
                            Text(OHText("はじめかたを見る", "查看使用說明"))
                                .font(FoamFont.bold(15, relativeTo: .subheadline))
                                .foregroundStyle(FoamTheme.ink)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(FoamTheme.ink.opacity(0.45))
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Divider().overlay(FoamTheme.ink.opacity(0.08))
                }

                supportExternalLink(
                    title: OHText("App Storeでレビューを書く", "到 App Store 撰寫評論"),
                    url: URL(string: "https://apps.apple.com/app/id6837734308?action=write-review")!
                )

                Divider().overlay(FoamTheme.ink.opacity(0.08))

                supportExternalLink(
                    title: OHText("プライバシーポリシー", "隱私權政策"),
                    url: URL(string: OHText("https://inazumimakoto.github.io/OurHours/privacy.html", "https://inazumimakoto.github.io/OurHours/zh-Hant/privacy.html"))!
                )

                Divider().overlay(FoamTheme.ink.opacity(0.08))

                supportExternalLink(
                    title: OHText("利用規約（Apple 標準 EULA）", "使用條款（Apple 標準 EULA）"),
                    url: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
                )

                Divider().overlay(FoamTheme.ink.opacity(0.08))

                supportExternalLink(
                    title: OHText("サポート・お問い合わせ", "支援與聯絡我們"),
                    url: URL(string: OHText("https://inazumimakoto.github.io/OurHours/support.html", "https://inazumimakoto.github.io/OurHours/zh-Hant/support.html"))!
                )
            }
        }
    }

    private func supportExternalLink(title: String, url: URL) -> some View {
        Link(destination: url) {
            HStack(spacing: 8) {
                Text(title)
                    .font(FoamFont.bold(15, relativeTo: .subheadline))
                    .foregroundStyle(FoamTheme.ink)
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(FoamTheme.ink.opacity(0.45))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private var releaseVersionRow: some View {
        HStack {
            Text(OHText("バージョン", "版本"))
                .font(FoamFont.medium(14, relativeTo: .subheadline))
                .foregroundStyle(FoamTheme.ink.opacity(0.76))
            Spacer()
            Text(appVersionLabel)
                .font(FoamFont.bold(14, relativeTo: .subheadline))
                .foregroundStyle(FoamTheme.ink)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity)
        .background {
            SoapBubbleSurface(
                cornerStyle: .roundedRect(20),
                prominence: .standard,
                isTogether: model.isTogetherNow,
                seed: 4.1,
                wobbleScale: 0.35,
                animated: false
            )
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: handleVersionRowTap)
    }

    private func handleVersionRowTap() {
        let now = Date.now
        if now.timeIntervalSince(lastVersionTapAt) > 2.0 {
            versionTapCount = 1
        } else {
            versionTapCount += 1
        }
        lastVersionTapAt = now
        if versionTapCount >= 5 {
            versionTapCount = 0
            lastVersionTapAt = .distantPast
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showDiagnosticsSheet = true
        }
    }

    // MARK: - Region 2: Plain Debug Section (Unstyled Developer Controls)

    #if DEBUG
    @ViewBuilder
    private func debugSection(state: EngineSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(OHText("DEBUG（開発・検証用）", "DEBUG（開發與測試）"))
                .font(.caption.monospaced().weight(.semibold))
                .foregroundStyle(FoamTheme.ink.opacity(0.55))
                .padding(.horizontal, 4)

            VStack(alignment: .leading, spacing: 14) {
                // 0. 実行環境・プレビュープリセット・擬似タイマー
                debugBlock(title: OHText("実行環境", "執行環境")) {
                    debugRow("Bundle ID", value: Bundle.main.bundleIdentifier ?? OHText("不明", "未知"))
                    Divider()
                    debugRow(
                        OHText("BLE チャンネル", "BLE 頻道"),
                        value: BLEConstants.isDebugChannel ? "DEV (...D001)" : "PROD (...0001)"
                    )
                    Divider()
                    debugRow("CloudKit", value: "Development (DEBUG)")
                    Divider()
                    debugRow(
                        OHText("モード", "模式"),
                        value: activeDebugPreset.map { OHText("プリセット: \($0.shortBadgeTitle)", "預設情境：\($0.shortBadgeTitle)") } ?? OHText("通常（ライブ）", "一般（即時）")
                    )
                }

                debugBlock(title: OHText("OurHours Plus（課金テスト）", "OurHours Plus（購買測試）")) {
                    let plus = model.plusManager
                    let resolved = model.resolvedPlusStatus
                    debugRow(OHText("現在の判定", "目前狀態"), value: resolved.isPlus ? OHText("Plus 有効", "Plus 已啟用") : OHText("無料", "免費"))
                    Divider()
                    Toggle(OHText("デバッグ用：課金（Plus）ON", "偵錯：啟用 Plus"), isOn: debugPlusToggleBinding)
                        .font(.subheadline.weight(.semibold))
                    Divider()
                    debugRow(OHText("読込済み商品", "已載入的商品"), value: "\(plus.productsByID.count) / \(PlusProductID.all.count)")
                    Divider()
                    let priceSummary = [
                        plus.displayPrice(for: .yearly),
                        plus.displayPrice(for: .monthly),
                        plus.displayPrice(for: .lifetime)
                    ].compactMap { $0 }.joined(separator: " / ")
                    debugRow(
                        OHText("取得価格", "取得的價格"),
                        value: priceSummary.isEmpty ? (plus.debugProductHint ?? plus.productLoadError ?? OHText("未読込（Xcode Run起動が必要）", "尚未載入（需從 Xcode 執行）")) : priceSummary
                    )
                    Divider()
                    debugRow(
                        "Widget App Group",
                        value: WidgetSnapshotStore.isAppGroupContainerAvailable ? OHText("利用可能", "可使用") : OHText("未有効（署名確認）", "未啟用（請檢查簽章）")
                    )
                    Divider()
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(PlusDebugOverride.allCases) { mode in
                            let selected = plus.debugOverride == mode
                            Button {
                                plus.debugOverride = mode
                            } label: {
                                Text(mode.displayName)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 4)
                                    .background(
                                        selected ? Color.accentColor.opacity(0.20) : Color.secondary.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Divider()
                    HStack(spacing: 12) {
                        Button(OHText("Paywall を開く", "開啟付費頁面")) {
                            paywallTrigger = .settings
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)

                        Spacer()

                        Button(OHText("ウィジェット同期", "同步小工具")) {
                            model.publishWidgetSnapshot(forceReload: true)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)

                        Button(OHText("StoreKit 再読込", "重新載入 StoreKit")) {
                            Task { await plus.refreshAll() }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    }
                }

                debugBlock(title: OHText("プレビュープリセット（実データ保護）", "預覽情境（保護實際資料）")) {
                    Text(OHText("実端末のペア設定・記録・CloudKit には一切触れず、一時サンドボックスで画面を確認できます。", "使用暫時的沙盒預覽畫面，不會更動實際裝置上的配對、紀錄或 CloudKit 資料。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(DebugPreviewPreset.allCases) { preset in
                        Divider()
                        Button {
                            onSelectDebugPreset?(preset)
                        } label: {
                            HStack(alignment: .center, spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text(preset.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                if activeDebugPreset == preset {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    if activeDebugPreset != nil {
                        Divider()
                        Button(OHText("通常モード（ライブ）に戻す", "返回一般模式（即時）")) {
                            onSelectDebugPreset?(nil)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    }
                }

                debugBlock(title: OHText("擬似タイマー（シャボン玉成長テスト）", "模擬計時器（泡泡成長測試）")) {
                    Text(OHText("ディスクや CloudKit へ書き込まず、ホームの「いっしょにいるよ」タイマー表示だけを上書きします。", "只覆寫首頁的相處計時器，不會寫入磁碟或 CloudKit。"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    let presets: [(title: String, seconds: TimeInterval?)] = [
                        (OHText("オフ", "關閉"), nil),
                        (OHText("2分", "2 分鐘"), 2 * 60),
                        (OHText("1時間", "1 小時"), 3600),
                        (OHText("4時間", "4 小時"), 4 * 3600),
                        (OHText("10時間", "10 小時"), 10 * 3600),
                        (OHText("16時間", "16 小時"), 16 * 3600)
                    ]
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(presets, id: \.title) { item in
                            let isOffSelected = item.seconds == nil && model.debugSimulatedActiveSessionStart == nil
                            Button {
                                model.debugSimulatedActiveSessionStart = item.seconds.map {
                                    Date.now.addingTimeInterval(-$0)
                                }
                            } label: {
                                Text(item.title)
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        isOffSelected ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if let simulatedStart = model.debugSimulatedActiveSessionStart {
                        let minutes = max(0, Int(Date.now.timeIntervalSince(simulatedStart) / 60))
                        Text(OHText("模擬タイマー稼働中（開始: \(minutes)分前）", "模擬計時器運作中（\(minutes) 分鐘前開始）"))
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                debugBlock(title: OHText("シャボン玉アンロック＆起動アニメ検証", "測試泡泡解鎖與啟動動畫")) {
                    Toggle(OHText("全アイテムを一時アンロック", "暫時解鎖所有物品"), isOn: Binding(
                        get: { model.debugUnlockAllBubbleItems },
                        set: { model.debugUnlockAllBubbleItems = $0 }
                    ))
                    .font(.subheadline)

                    let unlockPresets: [(title: String, hours: Double, days: Int)] = [
                        (OHText("リセット", "重設"), 0, 0),
                        (OHText("+15時間 / +7日", "+15 小時 / +7 天"), 15, 7),
                        (OHText("+200時間 / +100日", "+200 小時 / +100 天"), 200, 100),
                        (OHText("+1095時間 / +365日", "+1095 小時 / +365 天"), 1095, 365)
                    ]
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                        ForEach(unlockPresets, id: \.title) { preset in
                            Button {
                                model.debugBonusHours = preset.hours
                                model.debugBonusDays = preset.days
                                if preset.hours == 0 && preset.days == 0 {
                                    model.debugUnlockAllBubbleItems = false
                                    model.debugSimulatedEvents.removeAll()
                                }
                                model.evaluateBubbleUnlocks(allowNotification: preset.hours > 0 || preset.days > 0)
                            } label: {
                                Text(preset.title)
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Divider()
                    Text(OHText("イベント解放テスト", "測試活動解鎖"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                        ForEach(BubbleEventKind.allCases) { event in
                            let active = model.debugSimulatedEvents.contains(event)
                            Button {
                                if active {
                                    model.debugSimulatedEvents.remove(event)
                                } else {
                                    model.debugSimulatedEvents.insert(event)
                                    model.evaluateBubbleUnlocks(allowNotification: true)
                                }
                            } label: {
                                Text(event.displayName)
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 4)
                                    .background(
                                        active ? Color.accentColor.opacity(0.20) : Color.secondary.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let onReplayLaunchAnimation {
                        Divider()
                        Button(OHText("起動アニメーションを再生", "播放啟動動畫")) {
                            dismiss()
                            onReplayLaunchAnimation()
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    }
                }

                // 1. ペア内部情報
                debugBlock(title: OHText("ペア内部情報", "配對內部資訊")) {
                    if let pair = state.pairConfiguration {
                        debugRow(OHText("ペアID", "配對 ID"), value: String(pair.pairID.uuidString.prefix(8)))
                        Divider()
                        debugRow(OHText("この端末の役割", "此裝置的角色"), value: pair.localRole.shortCode)
                        Divider()
                        debugRow(OHText("鍵の世代", "金鑰世代"), value: String(pair.keyEpoch))
                        Divider()
                        debugRow(OHText("設定日時", "設定時間"), value: pair.createdAt.formatted())
                    } else {
                        Text(OHText("未設定", "尚未設定"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }

                // 2. 記録・メモ同期（CloudKit）
                debugBlock(title: OHText("記録・メモを同期（CloudKit）", "同步紀錄與筆記（CloudKit）")) {
                    debugRow(OHText("同期状態", "同步狀態"), value: model.historySyncStatusText)
                    Divider()
                    debugRow(OHText("保存先", "儲存位置"), value: model.pairSpaceStatusText)
                    Divider()
                    debugRow(OHText("相手のBLE記録", "對方的 BLE 紀錄"), value: OHText("\(model.syncedPeerSessionCount)件", "\(model.syncedPeerSessionCount) 筆"))
                    Divider()
                    Button(OHText("今すぐ記録・メモを同期", "立即同步紀錄與筆記")) {
                        Task { await model.syncSharedHistoryNow() }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .disabled(model.isHistorySyncing || !state.isPaired)
                }

                // 3. 位置情報補完デバッグ
                debugBlock(title: OHText("位置情報補完デバッグ", "位置補記偵錯")) {
                    HStack(alignment: .top) {
                        Text(OHText("取得状態", "取得狀態"))
                            .font(.subheadline)
                        Spacer(minLength: 12)
                        Text(model.locationMonitor.statusDescription)
                            .font(.caption)
                            .foregroundStyle(model.locationMonitor.isReducedAccuracyWarning ? .orange : .secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    if let lastCapture = model.locationMonitor.lastCaptureDate {
                        Divider()
                        debugRow(OHText("直近の位置取得", "上次取得位置"), value: lastCapture.formatted())
                    }
                    Divider()
                    debugRow(OHText("CloudKit 同期", "CloudKit 同步"), value: model.locationSyncStatusText)
                    Divider()
                    debugRow(OHText("位置補完で一致", "位置比對成功"), value: OHText("\(model.locationMatchedSessions.count)件", "\(model.locationMatchedSessions.count) 筆"))
                    Divider()
                    Button(OHText("今すぐ位置情報を同期・突き合わせ", "立即同步並比對位置資訊")) {
                        Task { await model.syncLocationNow(requestFreshFix: true) }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .disabled(model.isLocationSyncing || !state.isPaired || !model.locationMonitor.isEnabled)
                }

                // 4. Bluetooth
                debugBlock(title: "Bluetooth") {
                    debugRow("Central", value: state.centralState)
                    Divider()
                    debugRow("Peripheral", value: state.peripheralState)
                    Divider()
                    HStack(spacing: 8) {
                        StatusBadge(title: state.isScanning ? OHText("探索中", "掃描中") : OHText("探索停止", "已停止掃描"), active: state.isScanning)
                        StatusBadge(title: state.isAdvertising ? OHText("広告中", "廣播中") : OHText("広告停止", "已停止廣播"), active: state.isAdvertising)
                    }
                    Divider()
                    debugRow(OHText("認証済みリンク", "已驗證的連結"), value: String(state.activeLinkCount))
                    ForEach(state.activeLinksSummary, id: \.self) { summary in
                        Text(summary)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Divider()
                    HStack {
                        Text(state.activeSession == nil ? OHText("直近の接続経路", "最近的連線方式") : OHText("接続経路", "連線方式"))
                            .font(.subheadline)
                        Spacer()
                        if let path = state.activeSession?.connectionPath ?? state.lastConnectionPath {
                            StatusBadge(title: path.rawValue, active: state.activeSession != nil)
                        } else {
                            Text(OHText("未接続", "尚未連線"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    debugRow(OHText("最終認証", "上次驗證"), value: state.lastAuthDate?.formatted() ?? OHText("未認証", "尚未驗證"))
                    if let error = state.lastErrorMessage {
                        Divider()
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }

                // 5. 診断
                debugBlock(title: OHText("診断", "診斷")) {
                    if let onReplayOnboarding {
                        Button(OHText("オンボードをもう一度見る", "重新查看新手引導"), action: onReplayOnboarding)
                            .font(.subheadline.weight(.semibold))
                        Divider()
                    }
                    NavigationLink {
                        LogsView()
                    } label: {
                        HStack {
                            Text(OHText("BLE 診断ログ・書き出し", "匯出 BLE 診斷記錄"))
                                .font(.subheadline)
                                .foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Divider()
                    Button(OHText("デバッグログを消去", "清除偵錯記錄"), role: .destructive) {
                        confirmClear = true
                    }
                    .font(.subheadline.weight(.semibold))
                    .confirmationDialog(OHText("この端末のログを消去しますか？", "要清除此裝置的紀錄嗎？"), isPresented: $confirmClear, titleVisibility: .visible) {
                        Button(OHText("消去する", "清除"), role: .destructive) { model.clearLogs() }
                        Button(OHText("キャンセル", "取消"), role: .cancel) {}
                    } message: {
                        Text(OHText("記録中の区間を含め、保存した記録区間と診断イベントをすべて消去します。この操作は取り消せません。", "將清除所有已儲存的相處時段和診斷事件，包括正在記錄的時段。此操作無法復原。"))
                    }
                }
            }
            .padding(14)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(UIColor.secondarySystemGroupedBackground))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.black.opacity(0.08), lineWidth: 1)
                    }
            }
            .font(.system(.subheadline))
            .foregroundStyle(Color.primary)
        }
        .padding(.top, 10)
    }

    @ViewBuilder
    private func debugBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(UIColor.systemBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private func debugRow(_ title: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.subheadline)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }
    #endif
}

private struct AvatarEditSource: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct PartnerNicknameEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var nicknameDraft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            FoamTheme.sky(together: model.isTogetherNow)
                .ignoresSafeArea()
            FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                ZStack {
                    Text(OHText("相手の呼び方", "另一半的暱稱"))
                        .font(FoamFont.bold(20, relativeTo: .title3))
                        .foregroundStyle(FoamTheme.ink)
                    HStack {
                        FoamRoundIconButton(size: 40, accessibilityLabel: OHText("戻る", "返回")) {
                            dismiss()
                        } icon: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(FoamTheme.ink.opacity(0.82))
                        }
                        Spacer()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 8)

                ScrollView {
                    VStack(spacing: 16) {
                        ReleaseBubbleCard(title: OHText("相手の呼び方", "另一半的暱稱"), isTogether: model.isTogetherNow, seed: 1.8) {
                            VStack(alignment: .leading, spacing: 10) {
                                TextField(OHText("ニックネーム（任意）", "暱稱（選填）"), text: $nicknameDraft)
                                    .accessibilityLabel(OHText("相手の呼び方（任意）", "另一半的暱稱（選填）"))
                                    .textFieldStyle(.roundedBorder)
                                    .submitLabel(.done)
                                    .focused($isFocused)
                                    .onSubmit(save)

                                Text(OHText("設定のペア欄に表示される呼び方です（この端末のみ保存）", "在「設定」的配對區域顯示，僅儲存在此裝置上"))
                                    .font(FoamFont.regular(12.5, relativeTo: .caption))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.64))
                            }
                        }

                        Button(OHText("保存", "儲存"), action: save)
                            .buttonStyle(FoamPrimaryActionStyle())

                        if !nicknameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || !model.partnerNickname.isEmpty {
                            Button(OHText("未設定にする", "設為未設定")) {
                                model.setPartnerNickname("")
                                dismiss()
                            }
                            .font(FoamFont.bold(14, relativeTo: .subheadline))
                            .foregroundStyle(FoamTheme.ink.opacity(0.72))
                            .frame(minHeight: 44)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 34)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .font(FoamFont.medium(16))
        .foregroundStyle(FoamTheme.ink)
        .preferredColorScheme(.light)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            nicknameDraft = model.partnerNickname
        }
    }

    private func save() {
        model.setPartnerNickname(nicknameDraft)
        dismiss()
    }
}

private struct CalendarMarkSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        ZStack {
            FoamTheme.sky(together: model.isTogetherNow)
                .ignoresSafeArea()
            FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        markCard(
                            title: OHText("記念日の印", "紀念日標記"),
                            seed: 1.8,
                            styles: AnniversaryMarkStyle.allCases,
                            selection: model.anniversaryMarkStyle,
                            onSelect: model.setAnniversaryMarkStyle
                        ) { style in
                            (style.displayName, style.symbolName, style.tintColor)
                        }

                        markCard(
                            title: OHText("自分の誕生日の印", "我的生日標記"),
                            seed: 2.1,
                            styles: BirthdayMarkStyle.allCases,
                            selection: model.myBirthdayMarkStyle,
                            onSelect: model.setMyBirthdayMarkStyle
                        ) { style in
                            (style.displayName, style.symbolName, style.tintColor(for: model.localBubbleColor))
                        }

                        markCard(
                            title: OHText("相手の誕生日の印", "另一半的生日標記"),
                            seed: 2.8,
                            styles: BirthdayMarkStyle.allCases,
                            selection: model.partnerBirthdayMarkStyle,
                            onSelect: model.setPartnerBirthdayMarkStyle
                        ) { style in
                            (style.displayName, style.symbolName, style.tintColor(for: model.partnerBubbleColor))
                        }

                        Text(OHText("バレンタイン・ホワイトデー・クリスマスは自動で表示されます。印の設定はこの端末ごとに保存されます。", "情人節、白色情人節與聖誕節會自動顯示。標記設定會分別儲存在各自的裝置上。"))
                            .font(FoamFont.regular(12.5, relativeTo: .caption))
                            .foregroundStyle(FoamTheme.ink.opacity(0.68))
                            .padding(.horizontal, 6)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 34)
                }
            }
        }
        .foregroundStyle(FoamTheme.ink)
        .preferredColorScheme(.light)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var header: some View {
        HStack(spacing: 8) {
            FoamRoundIconButton(size: 40, accessibilityLabel: OHText("戻る", "返回")) {
                dismiss()
            } icon: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(FoamTheme.ink.opacity(0.82))
            }
            Text(OHText("カレンダーの印", "行事曆標記"))
                .font(FoamFont.bold(20, relativeTo: .title3))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            Color.clear
                .frame(width: 40, height: 1)
                .accessibilityHidden(true)
        }
    }

    private func markCard<Style: Identifiable & Equatable>(
        title: String,
        seed: Double,
        styles: [Style],
        selection: Style,
        onSelect: @escaping (Style) -> Void,
        appearance: @escaping (Style) -> (title: String, symbolName: String?, tint: Color)
    ) -> some View {
        ReleaseBubbleCard(title: title, isTogether: model.isTogetherNow, seed: seed) {
            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(styles) { style in
                    let mark = appearance(style)
                    let isSelected = selection == style
                    Button {
                        onSelect(style)
                    } label: {
                        VStack(spacing: 4) {
                            CalendarMarkIcon(symbolName: mark.symbolName, tint: mark.tint)
                                .font(.system(size: 18, weight: .semibold))
                                .frame(height: 20)
                            Text(mark.title)
                                .font(FoamFont.bold(12.5, relativeTo: .caption))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.horizontal, 5)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(Color.white.opacity(isSelected ? 0.86 : 0.52), in: RoundedRectangle(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14)
                                .strokeBorder(isSelected ? FoamTheme.ink.opacity(0.36) : Color.white.opacity(0.72), lineWidth: 1)
                        }
                        .overlay(alignment: .topTrailing) {
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .padding(6)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title)、\(mark.title)")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }
}

private struct CalendarMarkIcon: View {
    let symbolName: String?
    let tint: Color

    var body: some View {
        Image(systemName: symbolName ?? "circle.slash")
            .foregroundStyle(symbolName == nil ? FoamTheme.ink.opacity(0.60) : tint)
            .accessibilityHidden(true)
    }
}

struct OptionalProfileDateRow: View {
    let title: String
    var unsetTitle: String? = nil
    var clearTitle = OHText("クリア", "清除")
    var showsClearButton = true
    var showsTodayButton = true
    @Binding var date: CalendarDateValue?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                setExpanded(!expanded)
            } label: {
                HStack(spacing: 8) {
                    Text(date == nil ? (unsetTitle ?? title) : title)
                    Spacer(minLength: 4)
                    if date != nil || unsetTitle == nil {
                        Text(date?.formattedJapanese ?? OHText("未設定", "尚未設定"))
                            .foregroundStyle(FoamTheme.ink.opacity(0.72))
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .accessibilityHidden(true)
                }
                .font(FoamFont.bold(15, relativeTo: .subheadline))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? OHText("展開中", "已展開") : OHText("折りたたみ", "已收合"))

            if expanded {
                DatePicker(title, selection: Binding(
                    get: { min(date?.toDate() ?? .now, .now) },
                    set: { date = CalendarDateValue(date: $0) }
                ), in: ...Date.now, displayedComponents: .date)
                .datePickerStyle(.compact)

                if (showsTodayButton && date == nil) || showsClearButton {
                    HStack(spacing: 16) {
                        if showsTodayButton && date == nil {
                            Button(OHText("今日に設定", "設為今天")) { date = CalendarDateValue(date: .now) }
                        }
                        Spacer(minLength: 4)
                        if showsClearButton {
                            Button(clearTitle) {
                                if date != nil { date = nil }
                                setExpanded(false)
                            }
                            .disabled(date == nil && unsetTitle == nil)
                        }
                    }
                    .font(FoamFont.bold(14, relativeTo: .subheadline))
                    .frame(minHeight: 44)
                }
            }
        }
    }

    private func setExpanded(_ value: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            expanded = value
        }
    }
}

struct ReleaseBubbleCard<Content: View>: View {
    let title: String
    let isTogether: Bool
    let seed: Double
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(FoamFont.bold(13.5, relativeTo: .footnote))
                .foregroundStyle(FoamTheme.ink.opacity(0.76))
                .padding(.horizontal, 6)
                .accessibilityAddTraits(.isHeader)

            content()
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    SoapBubbleSurface(
                        cornerStyle: .roundedRect(24),
                        prominence: .standard,
                        isTogether: isTogether,
                        seed: seed,
                        wobbleScale: 0.35,
                        animated: false
                    )
                }
        }
    }
}

#if DEBUG
private struct StatusBadge: View {
    let title: String
    let active: Bool
    var body: some View {
        Text(title)
            .font(.caption.bold())
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(active ? Color.green.opacity(0.18) : Color.secondary.opacity(0.12), in: Capsule())
    }
}
#endif
