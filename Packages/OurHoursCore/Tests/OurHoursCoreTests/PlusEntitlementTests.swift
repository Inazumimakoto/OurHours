import Foundation
import Testing
@testable import OurHoursCore

struct PlusEntitlementTests {
    @Test func featureLimitsMatchConfirmedSpec() {
        #expect(PlusFeatureLimits.freePhotoLimit == 300)
        #expect(PlusFeatureLimits.partnerSubscriptionGraceInterval == 7 * 24 * 60 * 60)
    }

    @Test func decodesLegacyOrUnknownGrantKindSafelyAsInactive() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let legacyJSON = """
        {
          "isActive": true,
          "kind": "legacyGrandfather",
          "expiresAt": null,
          "updatedAt": \(now.timeIntervalSinceReferenceDate)
        }
        """
        let decoded = try JSONDecoder().decode(SyncedPlusEntitlement.self, from: Data(legacyJSON.utf8))
        #expect(!decoded.isActive)
        #expect(decoded.kind == nil)
        #expect(!decoded.isCurrentlyValid(at: now))
    }

    @Test func resolvesEntitlementPriorityAndRedundantSubscriptionWarning() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let future = now.addingTimeInterval(30 * 24 * 60 * 60)
        let monthly = LocalPlusPurchaseRecord(
            productID: PlusProductID.monthly,
            expirationDate: future,
            isInIntroOffer: false,
            willAutoRenew: true,
            purchaseDate: now.addingTimeInterval(-100)
        )
        let yearly = LocalPlusPurchaseRecord(
            productID: PlusProductID.yearly,
            expirationDate: future,
            isInIntroOffer: true,
            willAutoRenew: true,
            purchaseDate: now.addingTimeInterval(-50)
        )
        let lifetime = LocalPlusPurchaseRecord(
            productID: PlusProductID.lifetime,
            expirationDate: nil,
            isInIntroOffer: false,
            willAutoRenew: nil,
            purchaseDate: now
        )

        // Free user
        let freeStatus = PlusEntitlementEvaluator.evaluate(
            localPurchases: [],
            partnerEntitlement: nil,
            now: now
        )
        #expect(!freeStatus.isPlus)
        #expect(freeStatus.source == .free)
        #expect(!freeStatus.shareableOwnEntitlement.isActive)
        #expect(!freeStatus.hasRedundantSubscriptionWithLifetime)
        #expect(!freeStatus.hasUnverifiedSubscriptionWithLifetime)

        // Yearly beats monthly
        let yearlyStatus = PlusEntitlementEvaluator.evaluate(
            localPurchases: [monthly, yearly],
            partnerEntitlement: nil,
            now: now
        )
        #expect(yearlyStatus.isPlus)
        #expect(yearlyStatus.source == .ownSubscription(kind: .yearly, expiresAt: future, isInTrial: true, willAutoRenew: true))
        #expect(yearlyStatus.shareableOwnEntitlement.kind == .yearly)

        // Lifetime beats active subscriptions and flags redundant auto-renewing subscription
        let lifetimeWithSub = PlusEntitlementEvaluator.evaluate(
            localPurchases: [yearly, lifetime],
            partnerEntitlement: nil,
            now: now
        )
        #expect(lifetimeWithSub.isPlus)
        #expect(lifetimeWithSub.source == .ownLifetime)
        #expect(lifetimeWithSub.shareableOwnEntitlement.kind == .lifetime)
        #expect(lifetimeWithSub.hasRedundantSubscriptionWithLifetime)
        #expect(!lifetimeWithSub.hasUnverifiedSubscriptionWithLifetime)

        // Cancelled subscription alongside lifetime does not warn
        let cancelledYearly = LocalPlusPurchaseRecord(
            productID: PlusProductID.yearly,
            expirationDate: future,
            isInIntroOffer: false,
            willAutoRenew: false,
            purchaseDate: now.addingTimeInterval(-50)
        )
        let lifetimeWithCancelledSub = PlusEntitlementEvaluator.evaluate(
            localPurchases: [cancelledYearly, lifetime],
            partnerEntitlement: nil,
            now: now
        )
        #expect(lifetimeWithCancelledSub.isPlus)
        #expect(!lifetimeWithCancelledSub.hasRedundantSubscriptionWithLifetime)
        #expect(!lifetimeWithCancelledSub.hasUnverifiedSubscriptionWithLifetime)

        // Unverified renewal status (`willAutoRenew == nil`) alongside lifetime sets unverified flag only
        let unverifiedYearly = LocalPlusPurchaseRecord(
            productID: PlusProductID.yearly,
            expirationDate: future,
            isInIntroOffer: false,
            willAutoRenew: nil,
            purchaseDate: now.addingTimeInterval(-50)
        )
        let lifetimeWithUnverifiedSub = PlusEntitlementEvaluator.evaluate(
            localPurchases: [unverifiedYearly, lifetime],
            partnerEntitlement: nil,
            now: now
        )
        #expect(!lifetimeWithUnverifiedSub.hasRedundantSubscriptionWithLifetime)
        #expect(lifetimeWithUnverifiedSub.hasUnverifiedSubscriptionWithLifetime)
    }

    @Test func evaluatesPartnerSharingAndOwnerGracePreservation() {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let expiry = base.addingTimeInterval(3600)

        let partnerLifetime = SyncedPlusEntitlement(isActive: true, kind: .lifetime, expiresAt: nil, updatedAt: base)
        let sharedLifetime = PlusEntitlementEvaluator.evaluate(
            localPurchases: [],
            partnerEntitlement: partnerLifetime,
            now: base.addingTimeInterval(365 * 24 * 60 * 60)
        )
        #expect(sharedLifetime.isPlus)
        #expect(sharedLifetime.source == .partnerShared(kind: .lifetime, expiresAt: nil))
        #expect(!sharedLifetime.shareableOwnEntitlement.isActive)

        let partnerSub = SyncedPlusEntitlement(isActive: true, kind: .yearly, expiresAt: expiry, updatedAt: base)

        let activeShared = PlusEntitlementEvaluator.evaluate(
            localPurchases: [],
            partnerEntitlement: partnerSub,
            now: base.addingTimeInterval(1800)
        )
        #expect(activeShared.isPlus)
        #expect(activeShared.source == .partnerShared(kind: .yearly, expiresAt: expiry))

        // Inside 7-day grace period (+6 days)
        let graceShared = PlusEntitlementEvaluator.evaluate(
            localPurchases: [],
            partnerEntitlement: partnerSub,
            now: expiry.addingTimeInterval(6 * 24 * 60 * 60)
        )
        #expect(graceShared.isPlus)
        #expect(graceShared.source == .partnerShared(kind: .yearly, expiresAt: expiry))

        // Past 7-day grace period (+8 days)
        let expiredShared = PlusEntitlementEvaluator.evaluate(
            localPurchases: [],
            partnerEntitlement: partnerSub,
            now: expiry.addingTimeInterval(8 * 24 * 60 * 60)
        )
        #expect(!expiredShared.isPlus)
        #expect(expiredShared.source == .free)

        // Explicitly revoked by partner
        let revokedPartner = SyncedPlusEntitlement(isActive: false, kind: nil, expiresAt: nil, updatedAt: base)
        let revokedStatus = PlusEntitlementEvaluator.evaluate(
            localPurchases: [],
            partnerEntitlement: revokedPartner,
            now: base
        )
        #expect(!revokedStatus.isPlus)
        #expect(revokedStatus.source == .free)

        // Owner side: preserve shareable grant during 7-day grace after ordinary expiry
        let ownerGraceStatus = PlusEntitlementEvaluator.evaluate(
            localPurchases: [],
            partnerEntitlement: nil,
            previousShareableOwnEntitlement: partnerSub,
            hasRecentRevocation: false,
            now: expiry.addingTimeInterval(3 * 24 * 60 * 60)
        )
        #expect(!ownerGraceStatus.isPlus)
        #expect(ownerGraceStatus.shareableOwnEntitlement.isActive)
        #expect(ownerGraceStatus.shareableOwnEntitlement.kind == .yearly)
        #expect(ownerGraceStatus.shareableOwnEntitlement.expiresAt == expiry)

        // Owner side: clear immediately on refund/revocation
        let ownerRevokedStatus = PlusEntitlementEvaluator.evaluate(
            localPurchases: [],
            partnerEntitlement: nil,
            previousShareableOwnEntitlement: partnerSub,
            hasRecentRevocation: true,
            now: expiry.addingTimeInterval(3 * 24 * 60 * 60)
        )
        #expect(!ownerRevokedStatus.shareableOwnEntitlement.isActive)
    }

    @Test func appliesDebugOverridesWithoutCorruptingShareableOwnState() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let lifetime = LocalPlusPurchaseRecord(productID: PlusProductID.lifetime, purchaseDate: now)

        let forcedFree = PlusEntitlementEvaluator.evaluate(
            localPurchases: [lifetime],
            partnerEntitlement: nil,
            now: now,
            debugOverride: .forceFree
        )
        #expect(!forcedFree.isPlus)
        #expect(forcedFree.source == .free)
        #expect(forcedFree.shareableOwnEntitlement.isActive)

        let forcedPlus = PlusEntitlementEvaluator.evaluate(
            localPurchases: [],
            partnerEntitlement: nil,
            now: now,
            debugOverride: .forcePlus
        )
        #expect(forcedPlus.isPlus)
        #expect(forcedPlus.source == .debugOverride)
        #expect(!forcedPlus.shareableOwnEntitlement.isActive)

        let forcedPartner = PlusEntitlementEvaluator.evaluate(
            localPurchases: [],
            partnerEntitlement: nil,
            now: now,
            debugOverride: .forcePartnerShared
        )
        #expect(forcedPartner.isPlus)
        if case .partnerShared = forcedPartner.source {
            // Expected
        } else {
            Issue.record("Expected partnerShared source for forcePartnerShared override")
        }
    }

    @Test func hasSameGrantIgnoresUpdatedAtTimestamp() {
        let t1 = Date(timeIntervalSince1970: 1_800_000_000)
        let t2 = t1.addingTimeInterval(500)
        let expiry = t1.addingTimeInterval(86_400)

        let a = SyncedPlusEntitlement(isActive: true, kind: .yearly, expiresAt: expiry, updatedAt: t1)
        let b = SyncedPlusEntitlement(isActive: true, kind: .yearly, expiresAt: expiry, updatedAt: t2)
        let c = SyncedPlusEntitlement(isActive: false, kind: nil, expiresAt: nil, updatedAt: t2)

        #expect(a.hasSameGrant(as: b))
        #expect(!a.hasSameGrant(as: c))
        #expect(!a.hasSameGrant(as: nil))
    }

    @Test func syncedRoleProfileMergesCosmeticsAndPlusIndependentlyAndCommutatively() throws {
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let expiry = base.addingTimeInterval(3600)
        let grant = SyncedPlusEntitlement(isActive: true, kind: .yearly, expiresAt: expiry, updatedAt: base)

        let profile = SyncedRoleProfile(
            bubbleColor: .skyBlue,
            birthday: nil,
            plusEntitlement: grant,
            updatedAt: base
        )
        let encoded = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(SyncedRoleProfile.self, from: encoded)
        #expect(decoded == profile)
        #expect(decoded.plusEntitlement == grant)

        let legacyJSON = """
        {
          "bubbleColor": "mint",
          "updatedAt": \(base.timeIntervalSinceReferenceDate)
        }
        """
        let legacyDecoded = try JSONDecoder().decode(SyncedRoleProfile.self, from: Data(legacyJSON.utf8))
        #expect(legacyDecoded.plusEntitlement == nil)

        // Newer cosmetic-only profile with nil plusEntitlement does NOT erase active Plus
        let olderWithPlus = JournalSnapshot(
            roleProfiles: ["A": SyncedRoleProfile(bubbleColor: .skyBlue, birthday: nil, plusEntitlement: grant, updatedAt: base)]
        )
        let newerLegacyCosmetic = JournalSnapshot(
            roleProfiles: ["A": SyncedRoleProfile(bubbleColor: .coral, birthday: nil, plusEntitlement: nil, updatedAt: base.addingTimeInterval(20))]
        )
        let m1 = JournalMerger.merge(local: olderWithPlus, remote: newerLegacyCosmetic)
        let m2 = JournalMerger.merge(local: newerLegacyCosmetic, remote: olderWithPlus)
        #expect(m1 == m2)
        #expect(m1.profile(for: .partnerA)?.bubbleColor == .coral)
        #expect(m1.profile(for: .partnerA)?.plusEntitlement == grant)

        // Newer revocation overrides older grant; exact tie resolves commutatively in favor of revocation
        let revokedGrant = SyncedPlusEntitlement(isActive: false, kind: nil, expiresAt: nil, updatedAt: base)
        let tiedActive = JournalSnapshot(
            roleProfiles: ["A": SyncedRoleProfile(bubbleColor: .skyBlue, birthday: nil, plusEntitlement: grant, updatedAt: base)]
        )
        let tiedRevoked = JournalSnapshot(
            roleProfiles: ["A": SyncedRoleProfile(bubbleColor: .skyBlue, birthday: nil, plusEntitlement: revokedGrant, updatedAt: base)]
        )
        let tieForward = JournalMerger.merge(local: tiedActive, remote: tiedRevoked)
        let tieReverse = JournalMerger.merge(local: tiedRevoked, remote: tiedActive)
        #expect(tieForward == tieReverse)
        #expect(tieForward.profile(for: .partnerA)?.plusEntitlement?.isActive == false)

        // Difference only in sub-millisecond plusEntitlement.updatedAt remains commutative
        let grantA = SyncedPlusEntitlement(isActive: true, kind: .yearly, expiresAt: expiry, updatedAt: base)
        let grantB = SyncedPlusEntitlement(isActive: true, kind: .yearly, expiresAt: expiry, updatedAt: base.addingTimeInterval(0.0001))
        let snapA = JournalSnapshot(roleProfiles: ["A": SyncedRoleProfile(bubbleColor: .skyBlue, birthday: nil, plusEntitlement: grantA, updatedAt: base)])
        let snapB = JournalSnapshot(roleProfiles: ["A": SyncedRoleProfile(bubbleColor: .skyBlue, birthday: nil, plusEntitlement: grantB, updatedAt: base)])
        #expect(JournalMerger.merge(local: snapA, remote: snapB) == JournalMerger.merge(local: snapB, remote: snapA))
    }

    @Test func journalStorePreservesGrantTimestampOnCosmeticEditsAndSupportsRevocation() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("OurHoursPlusTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = JournalStore(directory: tempDir)

        let grantTS = Date(timeIntervalSince1970: 1_800_000_000)
        let initialGrant = SyncedPlusEntitlement(isActive: true, kind: .lifetime, expiresAt: nil, updatedAt: grantTS)
        _ = try store.setRoleProfile(
            role: .partnerA,
            bubbleColor: .skyBlue,
            birthday: nil,
            plusEntitlement: initialGrant
        )

        // Cosmetic update with identical grant preserves `updatedAt == grantTS`
        let duplicateWithNewTS = SyncedPlusEntitlement(isActive: true, kind: .lifetime, expiresAt: nil, updatedAt: grantTS.addingTimeInterval(1000))
        let afterCosmetic = try store.setRoleProfile(
            role: .partnerA,
            bubbleColor: .mint,
            birthday: nil,
            plusEntitlement: duplicateWithNewTS
        )
        #expect(afterCosmetic.profile(for: .partnerA)?.bubbleColor == .mint)
        #expect(afterCosmetic.profile(for: .partnerA)?.plusEntitlement?.updatedAt == grantTS)

        // Passing nil preserves existing grant instead of wiping it
        let afterNilPass = try store.setRoleProfile(
            role: .partnerA,
            bubbleColor: .lavender,
            birthday: nil,
            plusEntitlement: nil
        )
        #expect(afterNilPass.profile(for: .partnerA)?.plusEntitlement == initialGrant)

        // Explicit revocation creates newer inactive tombstone
        let afterRevoke = try store.revokeRolePlusEntitlement(role: .partnerA, at: grantTS.addingTimeInterval(2000))
        #expect(afterRevoke.profile(for: .partnerA)?.plusEntitlement?.isActive == false)
        #expect((afterRevoke.profile(for: .partnerA)?.plusEntitlement?.updatedAt ?? .distantPast) > grantTS)
    }
}
