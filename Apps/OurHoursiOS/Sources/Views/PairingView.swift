import OurHoursCore
import SwiftUI
import UIKit

struct PairingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var stage: PairingStage = .choices

    var body: some View {
        VStack(spacing: 8) {
            Text(OHText("ペア設定", "配對設定"))
                .font(FoamFont.bold(20, relativeTo: .title3))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, minHeight: 44)
                .overlay(alignment: .trailing) {
                    FoamRoundIconButton(accessibilityLabel: OHText("閉じる", "關閉"), action: { dismiss() }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)

            PairingFlow(stage: $stage, autoShowExistingInvite: true, onFinish: { dismiss() })
        }
        .background {
            ZStack {
                FoamTheme.sky(together: model.isTogetherNow)
                FoamAmbientBackgroundView(isTogether: model.isTogetherNow, softened: true)
            }
            .ignoresSafeArea()
        }
        .font(FoamFont.medium(16))
        .foregroundStyle(FoamTheme.ink)
        .preferredColorScheme(.light)
    }
}

enum PairingStage: Equatable {
    case choices
    case invite(String, existing: Bool)
    case completion(PeerRole)
}

struct PairingFlow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var stage: PairingStage
    var autoShowExistingInvite = false
    var onSkip: (() -> Void)? = nil
    let onFinish: () -> Void

    @State private var manualURL = ""
    @State private var errorMessage: String?
    @State private var showScanner = false
    @State private var scannedURL: String?
    @State private var isPreparingInvite = false
    @State private var invitePreparationTask: Task<Void, Never>?

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 16) {
                    Color.clear.frame(height: 0).id("pairingTop")
                    switch stage {
                    case .choices:
                        if isPreparingInvite {
                            ProgressView(OHText("共有スペースを準備中…", "正在準備共享空間⋯"))
                                .font(FoamFont.regular(13.5, relativeTo: .footnote))
                                .tint(FoamTheme.ink)
                                .padding(16)
                        } else if model.snapshot.isPaired {
                            existingPair
                        } else {
                            pairingChoices
                        }
                    case let .invite(url, existing):
                        InviteCodeCard(inviteURL: url, isTogether: model.isTogetherNow)
                            .task(id: url) {
                                let upgradedURL = existing
                                    ? await model.ensureInviteShareURLForExistingPair()
                                    : existingInviteURL
                                guard let upgradedURL, !Task.isCancelled, stage == .invite(url, existing: existing),
                                      upgradedURL != url else { return }
                                stage = .invite(upgradedURL, existing: existing)
                            }
                            .onChange(of: model.snapshot.pairConfiguration?.cloudShareURL) {
                                guard let upgradedURL = existingInviteURL, upgradedURL != url,
                                      stage == .invite(url, existing: existing) else { return }
                                stage = .invite(upgradedURL, existing: existing)
                            }
                        if existing {
                            Button(onSkip == nil ? OHText("閉じる", "關閉") : OHText("ホームへ戻る", "回到首頁"), action: onFinish)
                                .buttonStyle(FoamPrimaryActionStyle())
                        } else {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(FoamTheme.ink)
                                Text(OHText("相手が読み取ると自動で次へ進みます…", "對方掃描後就會自動進入下一步⋯"))
                                    .font(FoamFont.regular(13.5, relativeTo: .footnote))
                                    .foregroundStyle(FoamTheme.ink.opacity(0.74))
                            }
                            .padding(.top, 4)

                            Button(OHText("手動で次へ進む", "手動進入下一步")) {
                                move(to: .completion(.partnerA))
                            }
                            .buttonStyle(FoamPrimaryActionStyle())
                        }
                    case let .completion(role):
                        PairingCompletionForm(
                            role: role,
                            nickname: model.partnerNickname,
                            anniversary: model.anniversaryDate,
                            actionTitle: onSkip == nil ? OHText("完了してはじめる", "完成並開始使用") : OHText("OurHoursをはじめる", "開始使用 OurHours"),
                            onFinish: onFinish
                        )
                    }
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .font(FoamFont.medium(14, relativeTo: .footnote))
                            .foregroundStyle(Color(red: 0.60, green: 0.19, blue: 0.23))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id("pairingError")
                    }
                }
                .frame(maxWidth: 460)
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onDisappear {
                invitePreparationTask?.cancel()
                invitePreparationTask = nil
                isPreparingInvite = false
            }
            .onChange(of: stage) { scroll.scrollTo("pairingTop", anchor: .top) }
            .onChange(of: errorMessage) {
                if errorMessage != nil { scroll.scrollTo("pairingError", anchor: .bottom) }
            }
            .onChange(of: model.hasPartnerConnectedForCurrentPair) {
                advanceFromInviteIfPartnerJoined()
            }
            .task(id: stage) {
                guard case let .invite(_, existing) = stage, !existing else { return }
                advanceFromInviteIfPartnerJoined()
                try? await Task.sleep(for: .seconds(2))
                while !Task.isCancelled {
                    if case let .invite(_, existingNow) = stage, !existingNow {
                        if !model.isHistorySyncing {
                            await model.syncSharedHistoryNow()
                        }
                        advanceFromInviteIfPartnerJoined()
                        try? await Task.sleep(for: .seconds(3))
                    } else {
                        break
                    }
                }
            }
        }
        .onAppear {
            if autoShowExistingInvite, stage == .choices, let url = existingInviteURL {
                stage = .invite(url, existing: true)
            }
        }
        .sheet(isPresented: $showScanner, onDismiss: useScannedURL) {
            QRScannerView { value in
                scannedURL = value
                showScanner = false
            }
        }
    }

    private var existingInviteURL: String? {
        guard let pair = model.snapshot.pairConfiguration, pair.localRole == .partnerA else { return nil }
        return PairingPayloadCodec.encode(pair, for: .partnerB)
    }

    private func advanceFromInviteIfPartnerJoined() {
        guard case let .invite(_, existing) = stage, !existing else { return }
        guard model.hasPartnerConnectedForCurrentPair else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        move(to: .completion(.partnerA))
    }

    private var existingPair: some View {
        VStack(spacing: 14) {
            FoamSoftCard {
                Label(OHText("現在ペア連携済みです", "目前已配對"), systemImage: "checkmark.circle.fill")
                    .font(FoamFont.bold(17, relativeTo: .headline))
                    .frame(maxWidth: .infinity)
            }
            if let url = existingInviteURL {
                Button(OHText("招待QRコードを表示", "顯示邀請 QR Code")) { move(to: .invite(url, existing: true)) }
                    .font(FoamFont.bold(15, relativeTo: .subheadline))
                    .foamButtonSurface(wobble: false)
            }
            Button(onSkip == nil ? OHText("閉じる", "關閉") : OHText("ホームへ戻る", "回到首頁"), action: onFinish)
                .buttonStyle(FoamPrimaryActionStyle())
        }
    }

    private var pairingChoices: some View {
        VStack(spacing: 16) {
            if onSkip == nil {
                ReleaseBubbleCard(title: OHText("プライバシーと仕組み", "隱私權與運作方式"), isTogether: model.isTogetherNow, seed: 1.4) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(OHText("画面を閉じている間も、Bluetoothと暗号化した位置滞在ログの突き合わせで「一緒にいる時間」を自動記録します。", "即使螢幕關閉，OurHours 也會透過藍牙偵測，並比對加密的停留位置紀錄，自動記下你們相處的時間。"))
                        Text(OHText("現在地のリアルタイム共有や、滞在ログの地図表示は行いません。自動記録や位置補完は設定でいつでも停止できます。", "我們不會即時分享你的位置，也不會在地圖上顯示停留紀錄。你可以隨時在設定中關閉自動記錄或位置輔助記錄。"))
                    }
                    .font(FoamFont.regular(14, relativeTo: .footnote))
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(OHText("相手を招待する", "邀請另一半"))
                    .font(FoamFont.bold(13.5, relativeTo: .footnote))
                    .foregroundStyle(FoamTheme.ink.opacity(0.76))
                    .padding(.horizontal, 6)
                Button(onSkip == nil ? OHText("同意して招待QRコードを作成", "同意並建立邀請 QR Code") : OHText("招待QRコードを出す", "顯示邀請 QR Code"), systemImage: "qrcode", action: startInvite)
                    .buttonStyle(FoamPrimaryActionStyle())
                    .disabled(isPreparingInvite)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(OHText("相手の招待で設定する", "接受另一半的邀請"))
                    .font(FoamFont.bold(13.5, relativeTo: .footnote))
                    .foregroundStyle(FoamTheme.ink.opacity(0.76))
                    .padding(.horizontal, 6)

                Button(onSkip == nil ? OHText("同意してQRコードを読み取る", "同意並掃描 QR Code") : OHText("QRコードを読み取る", "掃描 QR Code"), systemImage: "qrcode.viewfinder") {
                    errorMessage = nil
                    showScanner = true
                }
                .buttonStyle(FoamPrimaryActionStyle())

                DisclosureGroup(OHText("招待URLを貼り付けて設定", "貼上邀請連結來配對")) {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("ourhours://…", text: $manualURL, axis: .vertical)
                            .accessibilityLabel(OHText("招待URL", "邀請連結"))
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .lineLimit(1...3)
                            .textFieldStyle(.roundedBorder)
                        Button(onSkip == nil ? OHText("同意して招待URLで設定", "同意並使用邀請連結配對") : OHText("招待URLで設定", "使用邀請連結配對")) { completePairing(manualURL) }
                            .buttonStyle(FoamCardActionStyle())
                            .disabled(manualURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.top, 10)
                }
                .font(FoamFont.medium(14, relativeTo: .subheadline))
                .tint(FoamTheme.ink)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Color.white.opacity(0.46))
                        .overlay {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.72), lineWidth: 1)
                        }
                )
            }

            if let onSkip {
                Button(action: onSkip) {
                    Text(OHText("今はひとりで始める", "先自己使用"))
                        .font(FoamFont.bold(15, relativeTo: .subheadline))
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func move(to nextStage: PairingStage) {
        errorMessage = nil
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            stage = nextStage
        }
    }

    private func startInvite() {
        guard !isPreparingInvite else { return }
        errorMessage = nil
        isPreparingInvite = true
        invitePreparationTask = Task {
            defer {
                if !Task.isCancelled {
                    invitePreparationTask = nil
                    isPreparingInvite = false
                }
            }
            do {
                let url = try await model.prepareInvitePairing()
                guard !Task.isCancelled else { return }
                move(to: .invite(url, existing: false))
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                errorMessage = error.localizedDescription
            }
        }
    }

    private func useScannedURL() {
        guard let scannedURL else { return }
        self.scannedURL = nil
        completePairing(scannedURL)
    }

    private func completePairing(_ url: String) {
        do {
            try model.completePairing(fromURLString: url.trimmingCharacters(in: .whitespacesAndNewlines))
            move(to: .completion(.partnerB))
        } catch is PairingPayloadError {
            errorMessage = OHText("招待URLを読み取れません。相手のOurHoursに表示された招待URL全体を確認してください。", "無法讀取邀請連結。請確認已完整貼上對方在 OurHours 中看到的邀請連結。")
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct InviteCodeCard: View {
    let inviteURL: String
    let isTogether: Bool
    @State private var qrImage: CGImage?
    @State private var copied = false

    var body: some View {
        ReleaseBubbleCard(title: OHText("相手を招待する", "邀請另一半"), isTogether: isTogether, seed: 2.1) {
            VStack(spacing: 12) {
                if let qrImage {
                    Image(qrImage, scale: 1, label: Text(OHText("ペア招待用QRコード", "配對邀請 QR Code")))
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 210)
                        .padding(18)
                        .background(.white, in: RoundedRectangle(cornerRadius: 18))
                    Text(OHText("相手のOurHoursでこのQRコードを読み取ってね。", "請對方用 OurHours 掃描這個 QR Code。"))
                        .font(FoamFont.regular(14, relativeTo: .footnote))
                        .multilineTextAlignment(.center)
                } else {
                    Text(OHText("QRコードを表示できません。招待URLを使用してください。", "無法顯示 QR Code，請改用邀請連結。"))
                        .font(FoamFont.medium(14, relativeTo: .footnote))
                    Text(inviteURL)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
                Button(copied ? OHText("招待URLをコピーしました", "已複製邀請連結") : OHText("招待URLをコピー", "複製邀請連結"), systemImage: copied ? "checkmark" : "doc.on.doc") {
                    UIPasteboard.general.setItems(
                        [["public.utf8-plain-text": inviteURL]],
                        options: [.localOnly: true, .expirationDate: Date.now.addingTimeInterval(300)]
                    )
                    copied = true
                }
                .buttonStyle(FoamCardActionStyle(fullWidth: false))
            }
            .frame(maxWidth: .infinity)
        }
        .onChange(of: inviteURL, initial: true) {
            qrImage = PairingPayloadCodec.generateQRCodeCGImage(from: inviteURL)
            copied = false
        }
    }
}

private struct PairingCompletionForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var nickname: String
    @State private var anniversary: CalendarDateValue?
    @State private var didEditAnniversary = false

    let role: PeerRole
    let actionTitle: String
    let onFinish: () -> Void

    init(role: PeerRole, nickname: String, anniversary: CalendarDateValue?, actionTitle: String, onFinish: @escaping () -> Void) {
        self.role = role
        self.actionTitle = actionTitle
        self.onFinish = onFinish
        _nickname = State(initialValue: nickname)
        _anniversary = State(initialValue: role == .partnerA ? (anniversary ?? CalendarDateValue(date: .now)) : anniversary)
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(OHText("ふたりのプロフィール", "兩人的基本資料"))
                .font(FoamFont.bold(25, relativeTo: .title2))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            ReleaseBubbleCard(title: OHText("相手の呼び方", "怎麼稱呼另一半"), isTogether: model.isTogetherNow, seed: 2.1) {
                TextField(OHText("ニックネーム（任意）", "暱稱（選填）"), text: $nickname)
                    .accessibilityLabel(OHText("相手の呼び方（任意）", "另一半的暱稱（選填）"))
                    .textFieldStyle(.roundedBorder)
            }

            if role == .partnerA {
                FoamSoftCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle(OHText("付き合った日（記念日）", "開始交往的日子（紀念日）"), isOn: Binding(
                            get: { anniversary != nil },
                            set: { enabled in
                                didEditAnniversary = true
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                                    anniversary = enabled ? CalendarDateValue(date: .now) : nil
                                }
                            }
                        ))
                        .toggleStyle(SoapBubbleToggleStyle(isTogether: model.isTogetherNow))
                        if anniversary != nil {
                            DatePicker(OHText("記念日", "紀念日"), selection: Binding(
                                get: { min(anniversary?.toDate() ?? .now, .now) },
                                set: {
                                    didEditAnniversary = true
                                    anniversary = CalendarDateValue(date: $0)
                                }
                            ), in: ...Date.now, displayedComponents: .date)
                            .datePickerStyle(.compact)
                        }
                    }
                }
            }

            Button(actionTitle) {
                model.setPartnerNickname(nickname)
                if role == .partnerA {
                    if let anniversary, didEditAnniversary || anniversary != model.anniversaryDate {
                        model.setAnniversaryDate(anniversary)
                    } else if anniversary == nil, didEditAnniversary, model.anniversaryDate != nil {
                        model.setAnniversaryDate(nil)
                    }
                }
                onFinish()
            }
            .buttonStyle(FoamPrimaryActionStyle())
        }
        .onChange(of: model.anniversaryDate) {
            if !didEditAnniversary, let synced = model.anniversaryDate { anniversary = synced }
        }
    }
}

struct FoamCardActionStyle: ButtonStyle {
    var fullWidth = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(FoamFont.bold(15, relativeTo: .subheadline))
            .multilineTextAlignment(.center)
            .foregroundStyle(FoamTheme.ink)
            .padding(.horizontal, 18)
            .padding(.vertical, 11)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 44)
            .background {
                Capsule()
                    .fill(Color.white.opacity(configuration.isPressed ? 0.56 : 0.78))
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.92), lineWidth: 1)
                    }
                    .shadow(color: FoamTheme.ink.opacity(0.06), radius: 5, y: 2)
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
            .opacity(isEnabled ? 1 : 0.5)
    }
}

struct FoamPrimaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(FoamFont.bold(16, relativeTo: .body))
            .multilineTextAlignment(.center)
            .foregroundStyle(FoamTheme.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background {
                SoapBubbleSurface(prominence: .vivid, seed: 2.7, wobbleScale: 0.35, animated: false)
            }
            .contentShape(Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.5)
    }
}
