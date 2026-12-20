import Foundation
import OurHoursWidgetShared

public enum PlusProductID {
    public static let subscriptionGroupName = "OurHours Plus"
    public static let monthly = "io.github.inazumimakoto.OurHours.plus.monthly"
    public static let yearly = "io.github.inazumimakoto.OurHours.plus.yearly"
    public static let lifetime = "io.github.inazumimakoto.OurHours.plus.lifetime"

    public static let all: [String] = [yearly, lifetime, monthly]
}

public enum PlusFeatureLimits {
    public static let freePhotoLimit = 300
    /// Grace interval after a partner's subscription expiry to absorb CloudKit renewal sync lag.
    public static let partnerSubscriptionGraceInterval: TimeInterval = 7 * 24 * 60 * 60
}

public enum PlusGrantKind: String, Codable, Sendable, Equatable, Hashable {
    case lifetime
    case yearly
    case monthly
}

public struct SyncedPlusEntitlement: Codable, Sendable, Equatable, Hashable {
    public let isActive: Bool
    public let kind: PlusGrantKind?
    public let expiresAt: Date?
    public let updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case isActive
        case kind
        case expiresAt
        case updatedAt
    }

    public init(
        isActive: Bool,
        kind: PlusGrantKind?,
        expiresAt: Date? = nil,
        updatedAt: Date = Date()
    ) {
        self.isActive = isActive
        self.kind = kind
        self.expiresAt = expiresAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedActive = try container.decode(Bool.self, forKey: .isActive)
        let rawKind = try container.decodeIfPresent(String.self, forKey: .kind)
        let decodedKind = rawKind.flatMap(PlusGrantKind.init(rawValue:))
        self.kind = decodedKind
        self.isActive = decodedActive && decodedKind != nil
        self.expiresAt = try container.decodeIfPresent(Date.self, forKey: .expiresAt)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    public func isCurrentlyValid(
        at now: Date = Date(),
        graceInterval: TimeInterval = PlusFeatureLimits.partnerSubscriptionGraceInterval
    ) -> Bool {
        guard isActive, let kind else { return false }
        switch kind {
        case .lifetime:
            return true
        case .yearly, .monthly:
            guard let expiresAt else { return false }
            return now <= expiresAt.addingTimeInterval(max(0, graceInterval))
        }
    }

    /// Compares the effective grant ignoring `updatedAt` so launch refreshes do not trigger redundant CloudKit syncs.
    public func hasSameGrant(as other: SyncedPlusEntitlement?) -> Bool {
        guard let other else { return false }
        guard isActive == other.isActive, kind == other.kind else { return false }
        switch (expiresAt, other.expiresAt) {
        case (nil, nil):
            return true
        case let (lhs?, rhs?):
            return abs(lhs.timeIntervalSince(rhs)) < 1.0
        default:
            return false
        }
    }
}

public struct LocalPlusPurchaseRecord: Codable, Sendable, Equatable, Hashable {
    public let productID: String
    public let expirationDate: Date?
    public let isInIntroOffer: Bool
    public let willAutoRenew: Bool?
    public let purchaseDate: Date

    public init(
        productID: String,
        expirationDate: Date? = nil,
        isInIntroOffer: Bool = false,
        willAutoRenew: Bool? = nil,
        purchaseDate: Date = Date()
    ) {
        self.productID = productID
        self.expirationDate = expirationDate
        self.isInIntroOffer = isInIntroOffer
        self.willAutoRenew = willAutoRenew
        self.purchaseDate = purchaseDate
    }
}

public enum PlusDebugOverride: String, Codable, Sendable, Equatable, CaseIterable, Identifiable {
    case automatic
    case forceFree
    case forcePlus
    case forcePartnerShared

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .automatic: "自動"
        case .forceFree: coreText("無料強制", "強制使用免費版")
        case .forcePlus: coreText("Plus強制", "強制啟用 Plus")
        case .forcePartnerShared: coreText("相手共有", "由對方共享")
        }
    }
}

public enum PlusAccessSource: Equatable, Sendable {
    case free
    case ownLifetime
    case ownSubscription(kind: PlusGrantKind, expiresAt: Date?, isInTrial: Bool, willAutoRenew: Bool?)
    case partnerShared(kind: PlusGrantKind, expiresAt: Date?)
    case debugOverride
}

public struct ResolvedPlusStatus: Equatable, Sendable {
    public let isPlus: Bool
    public let source: PlusAccessSource
    public let shareableOwnEntitlement: SyncedPlusEntitlement
    public let hasRedundantSubscriptionWithLifetime: Bool
    public let hasUnverifiedSubscriptionWithLifetime: Bool

    public init(
        isPlus: Bool,
        source: PlusAccessSource,
        shareableOwnEntitlement: SyncedPlusEntitlement,
        hasRedundantSubscriptionWithLifetime: Bool,
        hasUnverifiedSubscriptionWithLifetime: Bool = false
    ) {
        self.isPlus = isPlus
        self.source = source
        self.shareableOwnEntitlement = shareableOwnEntitlement
        self.hasRedundantSubscriptionWithLifetime = hasRedundantSubscriptionWithLifetime
        self.hasUnverifiedSubscriptionWithLifetime = hasUnverifiedSubscriptionWithLifetime
    }
}

public enum PlusEntitlementEvaluator {
    public static func evaluate(
        localPurchases: [LocalPlusPurchaseRecord],
        partnerEntitlement: SyncedPlusEntitlement?,
        previousShareableOwnEntitlement: SyncedPlusEntitlement? = nil,
        hasRecentRevocation: Bool = false,
        now: Date = Date(),
        debugOverride: PlusDebugOverride = .automatic
    ) -> ResolvedPlusStatus {
        let hasLifetime = localPurchases.contains { $0.productID == PlusProductID.lifetime }

        let activeSubscriptions = localPurchases.filter { record in
            guard record.productID == PlusProductID.yearly || record.productID == PlusProductID.monthly else {
                return false
            }
            if let expirationDate = record.expirationDate {
                return expirationDate > now
            }
            return true
        }

        let bestSubscription = activeSubscriptions.max { lhs, rhs in
            subscriptionRank(lhs) < subscriptionRank(rhs)
        }

        // Only raise the confirmed auto-renew warning when `willAutoRenew == true`.
        // `nil` means renewal status couldn't be verified yet, surfaced separately.
        let hasRedundantSubscriptionWithLifetime = hasLifetime && activeSubscriptions.contains {
            $0.willAutoRenew == true
        }
        let hasUnverifiedSubscriptionWithLifetime = hasLifetime
            && !hasRedundantSubscriptionWithLifetime
            && activeSubscriptions.contains { $0.willAutoRenew == nil }

        let shareableOwnEntitlement: SyncedPlusEntitlement
        if hasLifetime {
            shareableOwnEntitlement = SyncedPlusEntitlement(
                isActive: true,
                kind: .lifetime,
                expiresAt: nil,
                updatedAt: now
            )
        } else if let bestSubscription {
            let kind: PlusGrantKind = bestSubscription.productID == PlusProductID.yearly ? .yearly : .monthly
            shareableOwnEntitlement = SyncedPlusEntitlement(
                isActive: true,
                kind: kind,
                expiresAt: bestSubscription.expirationDate,
                updatedAt: now
            )
        } else if !hasRecentRevocation,
                  let previous = previousShareableOwnEntitlement,
                  previous.isActive,
                  let previousKind = previous.kind,
                  previousKind == .yearly || previousKind == .monthly,
                  let expiry = previous.expiresAt,
                  now <= expiry.addingTimeInterval(PlusFeatureLimits.partnerSubscriptionGraceInterval) {
            // Preserve the partner's 7-day grace window across ordinary subscription expiry
            // unless an explicit revocation/refund occurred.
            shareableOwnEntitlement = SyncedPlusEntitlement(
                isActive: true,
                kind: previousKind,
                expiresAt: expiry,
                updatedAt: now
            )
        } else {
            shareableOwnEntitlement = SyncedPlusEntitlement(
                isActive: false,
                kind: nil,
                expiresAt: nil,
                updatedAt: now
            )
        }

        switch debugOverride {
        case .forceFree:
            return ResolvedPlusStatus(
                isPlus: false,
                source: .free,
                shareableOwnEntitlement: shareableOwnEntitlement,
                hasRedundantSubscriptionWithLifetime: hasRedundantSubscriptionWithLifetime,
                hasUnverifiedSubscriptionWithLifetime: hasUnverifiedSubscriptionWithLifetime
            )
        case .forcePlus:
            return ResolvedPlusStatus(
                isPlus: true,
                source: .debugOverride,
                shareableOwnEntitlement: shareableOwnEntitlement,
                hasRedundantSubscriptionWithLifetime: hasRedundantSubscriptionWithLifetime,
                hasUnverifiedSubscriptionWithLifetime: hasUnverifiedSubscriptionWithLifetime
            )
        case .forcePartnerShared:
            return ResolvedPlusStatus(
                isPlus: true,
                source: .partnerShared(kind: .yearly, expiresAt: now.addingTimeInterval(365 * 24 * 60 * 60)),
                shareableOwnEntitlement: shareableOwnEntitlement,
                hasRedundantSubscriptionWithLifetime: hasRedundantSubscriptionWithLifetime,
                hasUnverifiedSubscriptionWithLifetime: hasUnverifiedSubscriptionWithLifetime
            )
        case .automatic:
            break
        }

        if hasLifetime {
            return ResolvedPlusStatus(
                isPlus: true,
                source: .ownLifetime,
                shareableOwnEntitlement: shareableOwnEntitlement,
                hasRedundantSubscriptionWithLifetime: hasRedundantSubscriptionWithLifetime,
                hasUnverifiedSubscriptionWithLifetime: hasUnverifiedSubscriptionWithLifetime
            )
        }

        if let bestSubscription {
            let kind: PlusGrantKind = bestSubscription.productID == PlusProductID.yearly ? .yearly : .monthly
            return ResolvedPlusStatus(
                isPlus: true,
                source: .ownSubscription(
                    kind: kind,
                    expiresAt: bestSubscription.expirationDate,
                    isInTrial: bestSubscription.isInIntroOffer,
                    willAutoRenew: bestSubscription.willAutoRenew
                ),
                shareableOwnEntitlement: shareableOwnEntitlement,
                hasRedundantSubscriptionWithLifetime: false,
                hasUnverifiedSubscriptionWithLifetime: false
            )
        }

        if let partnerEntitlement,
           partnerEntitlement.isCurrentlyValid(at: now),
           let partnerKind = partnerEntitlement.kind {
            return ResolvedPlusStatus(
                isPlus: true,
                source: .partnerShared(kind: partnerKind, expiresAt: partnerEntitlement.expiresAt),
                shareableOwnEntitlement: shareableOwnEntitlement,
                hasRedundantSubscriptionWithLifetime: false,
                hasUnverifiedSubscriptionWithLifetime: false
            )
        }

        return ResolvedPlusStatus(
            isPlus: false,
            source: .free,
            shareableOwnEntitlement: shareableOwnEntitlement,
            hasRedundantSubscriptionWithLifetime: false,
            hasUnverifiedSubscriptionWithLifetime: false
        )
    }

    private static func subscriptionRank(_ record: LocalPlusPurchaseRecord) -> (Int, TimeInterval) {
        let tier = record.productID == PlusProductID.yearly ? 2 : 1
        let expiry = record.expirationDate?.timeIntervalSince1970 ?? .greatestFiniteMagnitude
        return (tier, expiry)
    }
}
