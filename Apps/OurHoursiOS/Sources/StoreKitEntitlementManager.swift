import Foundation
import Observation
import os
import OurHoursCore
import StoreKit
import Synchronization
import UIKit

enum PlusPaywallTrigger: String, Identifiable, Equatable {
    case settings
    case videoUpload
    case photoLimit
    case customization
    case recap
    case widget

    var id: String { rawValue }

    var heroTitle: String {
        switch self {
        case .settings:
            OHText("ふたりの思い出を、もっと自由に", "自由收藏兩人的每段回憶")
        case .videoUpload:
            OHText("動画も思い出に残そう", "用影片留住回憶")
        case .photoLimit:
            OHText("写真を無制限に残そう", "想存多少照片都可以")
        case .customization:
            OHText("限定きせかえを解放しよう", "解鎖限定裝扮")
        case .recap:
            OHText("ふたりの振り返りを見よう", "一起回顧兩人時光")
        case .widget:
            OHText("ホームにふたりを飾ろう", "把兩人時光放上主畫面")
        }
    }

    var heroSubtitle: String {
        switch self {
        case .settings:
            OHText("動画も写真も制限なし。きせかえや振り返りで、ふたりの時間がもっと楽しく。", "照片和影片不限量，還有各式裝扮與精彩回顧，讓兩人的日常更有趣。")
        case .videoUpload:
            OHText("Plus ならデートや旅行の動画もそのまま保存して、いつでも見返せます。", "有了 Plus，約會和旅行的影片都能直接儲存，隨時重溫。")
        case .photoLimit:
            OHText("無料枠の\(PlusFeatureLimits.freePhotoLimit)枚を超えても、ふたりのアルバムを無制限に残せます。", "超過免費額度的 \(PlusFeatureLimits.freePhotoLimit) 張照片後，兩人的相簿依然可以無限收藏。")
        case .customization:
            OHText("Plus 限定のプレミアムパーツやホーム飾りで、ふたりだけの画面に。", "用 Plus 限定配件和首頁裝飾，打造專屬兩人的畫面。")
        case .recap:
            OHText("月間・年間レポートで、ふたりの過ごした時間と思い出を振り返れます。", "透過每月和年度回顧，重溫兩人的相處時光與美好回憶。")
        case .widget:
            OHText("ホーム画面やロック画面で、記念日や今月の合計時間をいつでも感じられます。", "隨時在主畫面和鎖定畫面查看紀念日與本月累計相處時間。")
        }
    }
}

enum PlusPlanKind: String, CaseIterable, Identifiable, Equatable {
    case yearly
    case lifetime
    case monthly

    var id: String { rawValue }

    var productID: String {
        switch self {
        case .yearly: PlusProductID.yearly
        case .lifetime: PlusProductID.lifetime
        case .monthly: PlusProductID.monthly
        }
    }

    var title: String {
        switch self {
        case .yearly: OHText("年間プラン", "年繳方案")
        case .lifetime: OHText("買い切り", "買斷")
        case .monthly: OHText("月間プラン", "月繳方案")
        }
    }
}

enum PlusPurchaseOutcome: Equatable {
    case purchased(productID: String)
    case cancelled
    case pending
    case failed(String)
}

@MainActor
@Observable
final class StoreKitEntitlementManager {
    private enum CacheKey {
        static let localPurchases = "ourhours.plus.cachedLocalPurchases"
        static let lastVerifiedSubGrant = "ourhours.plus.lastVerifiedSubGrant"
        static let debugOverride = "ourhours.plus.debugOverride"
    }

    private let userDefaults: UserDefaults
    private let updatesTask = Mutex<Task<Void, Never>?>(nil)
    private var hasStarted = false
    private var productsLoadTask: Task<Void, Never>?
    private var refreshChainTask: Task<Void, Never>?
    private var refreshGeneration = 0

    private(set) var productsByID: [String: Product] = [:]
    private(set) var isLoadingProducts = false
    private(set) var hasLoadedProducts = false
    private(set) var productLoadError: String?
    private(set) var debugProductHint: String?
    private(set) var isEligibleForYearlyIntroOffer = false
    private(set) var yearlyTrialDays = 7

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "OurHours",
        category: "StoreKit"
    )

    private(set) var hasCompletedInitialEntitlementRefresh = false
    private(set) var localPurchases: [LocalPlusPurchaseRecord]
    private(set) var lastVerifiedActiveSubscriptionGrant: SyncedPlusEntitlement?
    private(set) var hasRecentRevocation = false
    private(set) var pendingProductID: String?
    private(set) var isPurchasing = false
    private(set) var isRestoring = false
    private(set) var statusBannerMessage: String?
    private(set) var errorMessage: String?

    var isOperationInFlight: Bool {
        isPurchasing || isRestoring
    }

    #if DEBUG
    var debugOverride: PlusDebugOverride {
        didSet {
            userDefaults.set(debugOverride.rawValue, forKey: CacheKey.debugOverride)
        }
    }
    #endif

    @ObservationIgnored var onEntitlementsUpdated: (() -> Void)?

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        self.localPurchases = Self.loadCachedPurchases(from: userDefaults)
        if let grant = Self.loadCachedSubscriptionGrant(from: userDefaults),
           grant.isCurrentlyValid(at: Date()) {
            self.lastVerifiedActiveSubscriptionGrant = grant
        } else {
            self.lastVerifiedActiveSubscriptionGrant = nil
            userDefaults.removeObject(forKey: CacheKey.lastVerifiedSubGrant)
        }
        #if DEBUG
        self.debugOverride = userDefaults.string(forKey: CacheKey.debugOverride)
            .flatMap(PlusDebugOverride.init(rawValue:)) ?? .automatic
        #endif
    }

    deinit {
        updatesTask.withLock { task in
            task?.cancel()
            task = nil
        }
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true

        let task = Task { [weak self] in
            for await verificationResult in Transaction.updates {
                guard let self else { break }
                if case let .verified(transaction) = verificationResult {
                    guard PlusProductID.all.contains(transaction.productID) else { continue }
                    await self.refreshEntitlements()
                    await self.loadProducts()
                    await transaction.finish()
                }
            }
        }
        updatesTask.withLock { current in
            current?.cancel()
            current = task
        }

        Task { [weak self] in
            await self?.loadProducts()
            await self?.refreshEntitlements()
        }
    }

    func stop() {
        updatesTask.withLock { task in
            task?.cancel()
            task = nil
        }
        productsLoadTask?.cancel()
        productsLoadTask = nil
        refreshChainTask?.cancel()
        refreshChainTask = nil
        hasStarted = false
    }

    func clearFeedback() {
        statusBannerMessage = nil
        errorMessage = nil
    }

    func refreshAll() async {
        await loadProducts()
        await refreshEntitlements()
    }

    func loadProducts() async {
        if let existing = productsLoadTask {
            await existing.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoadProducts()
        }
        productsLoadTask = task
        await task.value
        productsLoadTask = nil
    }

    private func performLoadProducts() async {
        isLoadingProducts = true
        productLoadError = nil
        debugProductHint = nil
        defer { isLoadingProducts = false }

        #if DEBUG
        let bundleID = Bundle.main.bundleIdentifier ?? "(nil)"
        let requestedIDs = PlusProductID.all.joined(separator: ", ")
        Self.logger.debug("Loading StoreKit products for bundleID=\(bundleID, privacy: .public) ids=[\(requestedIDs, privacy: .public)]")
        #endif

        do {
            let clock = ContinuousClock()
            let start = clock.now
            let loaded = try await Product.products(for: PlusProductID.all)
            let elapsed = start.duration(to: clock.now)
            let elapsedMs = Int((Double(elapsed.components.seconds) * 1000.0) + (Double(elapsed.components.attoseconds) / 1e15))
            var mapped: [String: Product] = [:]
            for product in loaded {
                mapped[product.id] = product
            }
            productsByID = mapped
            hasLoadedProducts = !mapped.isEmpty

            #if DEBUG
            let summary = loaded.map { "\($0.id)=\($0.displayPrice)" }.joined(separator: ", ")
            Self.logger.debug("StoreKit loaded \(loaded.count, privacy: .public) products in \(elapsedMs, privacy: .public)ms: \(summary, privacy: .public)")
            #endif

            if let yearly = mapped[PlusProductID.yearly],
               let subscription = yearly.subscription {
                if let introOffer = subscription.introductoryOffer,
                   introOffer.paymentMode == .freeTrial {
                    yearlyTrialDays = Self.daysCount(for: introOffer.period, count: introOffer.periodCount)
                    isEligibleForYearlyIntroOffer = await subscription.isEligibleForIntroOffer
                } else {
                    yearlyTrialDays = 0
                    isEligibleForYearlyIntroOffer = false
                }
            } else {
                yearlyTrialDays = 0
                isEligibleForYearlyIntroOffer = false
            }

            if mapped.isEmpty {
                productLoadError = OHText("プラン情報を取得できませんでした。通信環境を確認して再試行してください。", "無法取得方案資訊，請檢查網路連線後再試一次。")
                #if DEBUG
                if elapsedMs >= 500 {
                    debugProductHint = OHText("StoreKit はローカルの OurHoursPlus.storekit ではなく Apple サーバーへ問い合わせました（\(elapsedMs)ms / 0件）。iPhone から Dev アプリを一度削除し、USB接続（またはシミュレータ）＋ Xcode Scheme → Run → Options → StoreKit Configuration = OurHoursPlus.storekit を確認して再インストールしてください。", "StoreKit 查詢了 Apple 伺服器，未使用本機 OurHoursPlus.storekit（\(elapsedMs) 毫秒，0 筆）。請從 iPhone 移除 Dev App，確認 USB 連線（或模擬器）和 Xcode Scheme → Run → Options → StoreKit Configuration = OurHoursPlus.storekit，再重新安裝。")
                } else {
                    debugProductHint = OHText("ローカル StoreKit から対象Product ID（\(PlusProductID.all.count)件）が0件でした（\(elapsedMs)ms）。OurHoursPlus.storekit の Product ID と Scheme 設定を確認してください。", "在本機 StoreKit 查詢 \(PlusProductID.all.count) 個產品 ID，未取得任何結果（\(elapsedMs) 毫秒）。請檢查 OurHoursPlus.storekit 的產品 ID 和 Scheme 設定。")
                }
                #endif
            }
        } catch {
            hasLoadedProducts = !productsByID.isEmpty
            isEligibleForYearlyIntroOffer = false
            productLoadError = OHText("料金情報の読み込みに失敗しました: \(error.localizedDescription)", "無法載入價格：\(error.localizedDescription)")
            #if DEBUG
            Self.logger.error("StoreKit Product.products failed: \(error.localizedDescription, privacy: .public)")
            debugProductHint = error.localizedDescription
            #endif
        }
    }

    func refreshEntitlements() async {
        refreshGeneration += 1
        let generation = refreshGeneration
        let previous = refreshChainTask
        let task = Task { [weak self] in
            _ = await previous?.value
            guard let self else { return }
            await self.performRefreshEntitlements()
        }
        refreshChainTask = task
        await task.value
        if refreshGeneration == generation {
            refreshChainTask = nil
        }
    }

    private func performRefreshEntitlements() async {
        let now = Date()
        var verifiedRecords: [LocalPlusPurchaseRecord] = []
        var transactionEntries: [(transaction: Transaction, statuses: [Product.SubscriptionInfo.Status])] = []
        var detectedRevocation = false

        for await verificationResult in Transaction.currentEntitlements {
            guard case let .verified(transaction) = verificationResult else { continue }
            guard PlusProductID.all.contains(transaction.productID) else { continue }
            if transaction.revocationDate != nil {
                detectedRevocation = true
                continue
            }

            if transaction.productID == PlusProductID.yearly || transaction.productID == PlusProductID.monthly {
                var statuses: [Product.SubscriptionInfo.Status] = []
                if let txStatus = await transaction.subscriptionStatus {
                    statuses = [txStatus]
                } else if let product = productsByID[transaction.productID],
                          let sub = product.subscription,
                          let loadedStatuses = try? await sub.status {
                    statuses = loadedStatuses
                }
                transactionEntries.append((transaction, statuses))
            } else {
                verifiedRecords.append(LocalPlusPurchaseRecord(
                    productID: transaction.productID,
                    expirationDate: transaction.expirationDate,
                    isInIntroOffer: transaction.offer?.type == .introductory,
                    willAutoRenew: nil,
                    purchaseDate: transaction.purchaseDate
                ))
            }
        }

        for (transaction, statuses) in transactionEntries {
            let matchedStatus = Self.matchingSubscriptionStatus(for: transaction.productID, from: statuses)
            var willAutoRenew: Bool?
            var effectiveExpiry = transaction.expirationDate
            if let matchedStatus,
               case let .verified(info) = matchedStatus.renewalInfo {
                willAutoRenew = info.willAutoRenew
                if matchedStatus.state == .inGracePeriod,
                   let graceExpiry = info.gracePeriodExpirationDate {
                    effectiveExpiry = max(effectiveExpiry ?? .distantPast, graceExpiry)
                }
            }
            verifiedRecords.append(LocalPlusPurchaseRecord(
                productID: transaction.productID,
                expirationDate: effectiveExpiry,
                isInIntroOffer: transaction.offer?.type == .introductory,
                willAutoRenew: willAutoRenew,
                purchaseDate: transaction.purchaseDate
            ))
        }

        // Check recent subscription revocation when no active subscription remains.
        let activeSubRecords = verifiedRecords.filter {
            ($0.productID == PlusProductID.yearly || $0.productID == PlusProductID.monthly)
            && ($0.expirationDate ?? .distantFuture) > now
        }
        if activeSubRecords.isEmpty && !detectedRevocation {
            for productID in [PlusProductID.yearly, PlusProductID.monthly] {
                if case let .verified(latestTx) = await Transaction.latest(for: productID),
                   latestTx.revocationDate != nil {
                    detectedRevocation = true
                    break
                }
            }
        }

        if let bestActiveSub = activeSubRecords.max(by: { lhs, rhs in
            let lTier = lhs.productID == PlusProductID.yearly ? 2 : 1
            let rTier = rhs.productID == PlusProductID.yearly ? 2 : 1
            if lTier != rTier { return lTier < rTier }
            return (lhs.expirationDate ?? .distantPast) < (rhs.expirationDate ?? .distantPast)
        }) {
            hasRecentRevocation = false
            let grantKind: PlusGrantKind = bestActiveSub.productID == PlusProductID.yearly ? .yearly : .monthly
            let grant = SyncedPlusEntitlement(
                isActive: true,
                kind: grantKind,
                expiresAt: bestActiveSub.expirationDate,
                updatedAt: now
            )
            lastVerifiedActiveSubscriptionGrant = grant
            Self.saveCachedSubscriptionGrant(grant, to: userDefaults)
        } else if detectedRevocation {
            hasRecentRevocation = true
            lastVerifiedActiveSubscriptionGrant = nil
            Self.saveCachedSubscriptionGrant(nil, to: userDefaults)
        } else if let cachedGrant = lastVerifiedActiveSubscriptionGrant,
                  !cachedGrant.isCurrentlyValid(at: now) {
            hasRecentRevocation = false
            lastVerifiedActiveSubscriptionGrant = nil
            Self.saveCachedSubscriptionGrant(nil, to: userDefaults)
        }

        // Refresh yearly intro offer eligibility if products are already loaded.
        if let yearlySub = productsByID[PlusProductID.yearly]?.subscription {
            if let intro = yearlySub.introductoryOffer, intro.paymentMode == .freeTrial {
                yearlyTrialDays = Self.daysCount(for: intro.period, count: intro.periodCount)
                isEligibleForYearlyIntroOffer = await yearlySub.isEligibleForIntroOffer
            } else {
                yearlyTrialDays = 0
                isEligibleForYearlyIntroOffer = false
            }
        }

        if let pendingID = pendingProductID,
           verifiedRecords.contains(where: { $0.productID == pendingID }) {
            pendingProductID = nil
        }

        localPurchases = verifiedRecords
        Self.saveCachedPurchases(verifiedRecords, to: userDefaults)
        hasCompletedInitialEntitlementRefresh = true
        onEntitlementsUpdated?()
    }

    @discardableResult
    func purchase(plan: PlusPlanKind) async -> PlusPurchaseOutcome {
        clearFeedback()
        guard !isPurchasing, !isRestoring else { return .cancelled }
        isPurchasing = true
        defer { isPurchasing = false }

        if !hasCompletedInitialEntitlementRefresh {
            await refreshEntitlements()
        }
        guard hasCompletedInitialEntitlementRefresh else {
            let msg = OHText("購入状況を確認できませんでした。少し待ってからもう一度お試しください。", "無法確認購買狀態，請稍後再試。")
            errorMessage = msg
            return .failed(msg)
        }

        let currentOwn = PlusEntitlementEvaluator.evaluate(
            localPurchases: localPurchases,
            partnerEntitlement: nil
        )
        if case .ownLifetime = currentOwn.source {
            let msg = OHText("買い切りプランをすでにお持ちです。", "你已經買斷了此方案。")
            errorMessage = msg
            return .failed(msg)
        }
        if case let .ownSubscription(activeKind, _, _, _) = currentOwn.source {
            let samePlan = (activeKind == .yearly && plan == .yearly)
                || (activeKind == .monthly && plan == .monthly)
            if samePlan {
                let msg = OHText("このプランはすでに契約中です。変更や解約はサブスクリプション管理から行えます。", "你已訂閱此方案。請前往「管理訂閱」變更或取消。")
                errorMessage = msg
                return .failed(msg)
            }
        }

        if productsByID[plan.productID] == nil {
            await loadProducts()
            if productsByID[plan.productID] == nil {
                let msg = productLoadError ?? OHText("商品情報を読み込めませんでした。しばらくしてからお試しください。", "無法載入商品資訊，請稍後再試。")
                errorMessage = msg
                return .failed(msg)
            }
            // Wait for the user to inspect newly loaded pricing/terms rather than buying unseen terms.
            statusBannerMessage = OHText("料金情報を読み込みました。内容をご確認の上もう一度お試しください。", "已載入價格，請確認內容後再試一次。")
            return .cancelled
        }

        guard let product = productsByID[plan.productID] else {
            let msg = productLoadError ?? OHText("商品情報を読み込めませんでした。", "無法載入商品資訊。")
            errorMessage = msg
            return .failed(msg)
        }

        do {
            let result = try await product.purchase()
            switch result {
            case let .success(.verified(transaction)):
                await refreshEntitlements()
                await loadProducts()
                await transaction.finish()
                pendingProductID = nil
                statusBannerMessage = OHText("\(plan.title)が有効になりました！", "已啟用\(plan.title)！")
                return .purchased(productID: transaction.productID)

            case let .success(.unverified(_, verificationError)):
                let msg = OHText("購入の検証に失敗しました（\(verificationError.localizedDescription)）。", "無法驗證這筆購買（\(verificationError.localizedDescription)）。")
                errorMessage = msg
                return .failed(msg)

            case .userCancelled:
                return .cancelled

            case .pending:
                pendingProductID = plan.productID
                statusBannerMessage = OHText("購入は承認待ちです。承認後に自動で有効になります。", "購買申請正在等待核准。核准後將自動啟用。")
                return .pending

            @unknown default:
                let msg = OHText("購入を完了できませんでした。もう一度お試しください。", "無法完成購買，請再試一次。")
                errorMessage = msg
                return .failed(msg)
            }
        } catch {
            let msg = OHText("購入処理でエラーが発生しました: \(error.localizedDescription)", "購買時發生錯誤：\(error.localizedDescription)")
            errorMessage = msg
            return .failed(msg)
        }
    }

    @discardableResult
    func restorePurchases() async -> Bool {
        clearFeedback()
        guard !isPurchasing, !isRestoring else { return false }
        isRestoring = true
        defer { isRestoring = false }

        do {
            try await AppStore.sync()
            await refreshEntitlements()
            await loadProducts()
            let hasPurchasedOwn = PlusEntitlementEvaluator.evaluate(
                localPurchases: localPurchases,
                partnerEntitlement: nil
            ).isPlus
            if hasPurchasedOwn {
                statusBannerMessage = OHText("購入情報を復元しました。", "已回復購買項目。")
                return true
            } else {
                statusBannerMessage = OHText("この Apple Account に有効な購入履歴は見つかりませんでした。", "找不到此 Apple 帳號的有效購買紀錄。")
                return false
            }
        } catch {
            errorMessage = OHText("購入の復元に失敗しました: \(error.localizedDescription)", "無法回復購買項目：\(error.localizedDescription)")
            return false
        }
    }

    func showManageSubscriptions() async {
        let windowScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let windowScene else { return }

        do {
            try await AppStore.showManageSubscriptions(in: windowScene)
            await refreshEntitlements()
            await loadProducts()
        } catch {
            errorMessage = OHText("サブスクリプション管理画面を開けませんでした: \(error.localizedDescription)", "無法開啟「管理訂閱」：\(error.localizedDescription)")
        }
    }

    // MARK: - Pricing Formatting (Currency-Safe + No Hardcoded Live Fallback)

    func product(for plan: PlusPlanKind) -> Product? {
        productsByID[plan.productID]
    }

    func displayPrice(for plan: PlusPlanKind) -> String? {
        productsByID[plan.productID]?.displayPrice
    }

    func monthlyEquivalentPrice(for plan: PlusPlanKind) -> String? {
        switch plan {
        case .yearly:
            guard let product = productsByID[PlusProductID.yearly] else { return nil }
            let perMonth = product.price / Decimal(12)
            return perMonth.formatted(product.priceFormatStyle)
        case .monthly:
            return displayPrice(for: .monthly)
        case .lifetime:
            return displayPrice(for: .lifetime)
        }
    }

    func perPersonMonthlyOrOneTimePrice(for plan: PlusPlanKind) -> String? {
        switch plan {
        case .yearly:
            guard let product = productsByID[PlusProductID.yearly] else { return nil }
            let perPersonMonth = product.price / Decimal(24)
            return perPersonMonth.formatted(product.priceFormatStyle)
        case .lifetime:
            guard let product = productsByID[PlusProductID.lifetime] else { return nil }
            let perPerson = product.price / Decimal(2)
            return perPerson.formatted(product.priceFormatStyle)
        case .monthly:
            guard let product = productsByID[PlusProductID.monthly] else { return nil }
            let perPerson = product.price / Decimal(2)
            return perPerson.formatted(product.priceFormatStyle)
        }
    }

    func yearlySavingsPercent() -> Int? {
        guard let monthly = productsByID[PlusProductID.monthly],
              let yearly = productsByID[PlusProductID.yearly] else {
            return nil
        }
        let annualizedMonthly = monthly.price * Decimal(12)
        guard annualizedMonthly > 0, yearly.price < annualizedMonthly else { return nil }
        let ratio = (annualizedMonthly - yearly.price) / annualizedMonthly
        let percent = NSDecimalNumber(decimal: ratio * Decimal(100)).doubleValue
        let rounded = Int(percent.rounded())
        return rounded > 0 ? rounded : nil
    }

    // MARK: - Helpers

    private static func matchingSubscriptionStatus(
        for productID: String,
        from statuses: [Product.SubscriptionInfo.Status]
    ) -> Product.SubscriptionInfo.Status? {
        let activeStates: Set<Product.SubscriptionInfo.RenewalState> = [
            .subscribed,
            .inGracePeriod,
            .inBillingRetryPeriod
        ]
        for status in statuses where activeStates.contains(status.state) {
            if case let .verified(info) = status.renewalInfo,
               info.currentProductID == productID {
                return status
            }
        }
        return nil
    }

    private static func daysCount(for period: Product.SubscriptionPeriod, count: Int) -> Int {
        let unitDays = switch period.unit {
        case .day: max(1, period.value)
        case .week: max(1, period.value * 7)
        case .month: max(1, period.value * 30)
        case .year: max(1, period.value * 365)
        @unknown default: 7
        }
        return unitDays * max(1, count)
    }

    private static func loadCachedPurchases(from defaults: UserDefaults) -> [LocalPlusPurchaseRecord] {
        guard let data = defaults.data(forKey: CacheKey.localPurchases),
              let decoded = try? JSONDecoder().decode([LocalPlusPurchaseRecord].self, from: data) else {
            return []
        }
        return decoded
    }

    private static func saveCachedPurchases(_ purchases: [LocalPlusPurchaseRecord], to defaults: UserDefaults) {
        if purchases.isEmpty {
            defaults.removeObject(forKey: CacheKey.localPurchases)
        } else if let encoded = try? JSONEncoder().encode(purchases) {
            defaults.set(encoded, forKey: CacheKey.localPurchases)
        }
    }

    private static func loadCachedSubscriptionGrant(from defaults: UserDefaults) -> SyncedPlusEntitlement? {
        guard let data = defaults.data(forKey: CacheKey.lastVerifiedSubGrant),
              let decoded = try? JSONDecoder().decode(SyncedPlusEntitlement.self, from: data) else {
            return nil
        }
        return decoded
    }

    private static func saveCachedSubscriptionGrant(_ grant: SyncedPlusEntitlement?, to defaults: UserDefaults) {
        if let grant, let encoded = try? JSONEncoder().encode(grant) {
            defaults.set(encoded, forKey: CacheKey.lastVerifiedSubGrant)
        } else {
            defaults.removeObject(forKey: CacheKey.lastVerifiedSubGrant)
        }
    }
}
