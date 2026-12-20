import CloudKit
import Foundation
import OurHoursCore

enum HistorySyncState: Sendable, Equatable {
    case idle
    case syncing
    case synced(Date, peerSessions: Int)
    case unavailable(String)
    case failed(String)
}

enum SyncStorageBackend: Sendable, Equatable {
    case privateZone
    case sharedZone
    case publicFallback
}

struct HistorySyncOutcome: Sendable {
    var succeeded: Bool {
        if case .synced = state { return true }
        return false
    }

    let state: HistorySyncState
    let journal: JournalSnapshot?
    let peerSessions: [SyncedPeerSession]?
    let peerRecordDetected: Bool
    let peerConfirmedRemoved: Bool
    let backend: SyncStorageBackend
    let recoveredOwnSessions: [EncounterSession]
    let didApplyRemoteChanges: Bool
    let invalidateContext: Bool

    init(
        state: HistorySyncState,
        journal: JournalSnapshot? = nil,
        peerSessions: [SyncedPeerSession]? = nil,
        peerRecordDetected: Bool = false,
        peerConfirmedRemoved: Bool = false,
        backend: SyncStorageBackend = .publicFallback,
        recoveredOwnSessions: [EncounterSession] = [],
        didApplyRemoteChanges: Bool = false,
        invalidateContext: Bool = false
    ) {
        self.state = state
        self.journal = journal
        self.peerSessions = peerSessions
        self.peerRecordDetected = peerRecordDetected
        self.peerConfirmedRemoved = peerConfirmedRemoved
        self.backend = backend
        self.recoveredOwnSessions = recoveredOwnSessions
        self.didApplyRemoteChanges = didApplyRemoteChanges
        self.invalidateContext = invalidateContext
    }
}

actor CloudKitHistorySync {
    private static let recordType = "PairSharedJournal"
    private static let signInMessage = OHText("iCloud にサインインすると相手と記録・メモを同期できます", "登入 iCloud 即可和另一半同步紀錄與筆記")

    private static func zoneObservationKey(for config: PairConfiguration) -> String {
        "ourhours.historyPeerInZone.\(PairSpaceCrypto.zoneName(for: config))"
    }

    private static func observedPeerKey(for config: PairConfiguration) -> String {
        "ourhours.historyPeerObserved.\(config.pairID.uuidString)"
    }

    private static func cleanupKey(for config: PairConfiguration) -> String {
        "ourhours.historyLegacyCleanup.\(config.pairID).\(config.localRole.shortCode)"
    }

    static func needsLegacyCleanup(for config: PairConfiguration) -> Bool {
        UserDefaults.standard.bool(forKey: cleanupKey(for: config))
    }

    static func hasObservedZone(for config: PairConfiguration) -> Bool {
        UserDefaults.standard.bool(forKey: zoneObservationKey(for: config))
    }

    static func clearObservedPeerState(for config: PairConfiguration) {
        UserDefaults.standard.removeObject(forKey: zoneObservationKey(for: config))
        UserDefaults.standard.removeObject(forKey: observedPeerKey(for: config))
        UserDefaults.standard.removeObject(forKey: cleanupKey(for: config))
    }

    private static func isMissingZoneError(_ error: Error) -> Bool {
        guard let error = error as? CKError else { return false }
        switch error.code {
        case .zoneNotFound, .userDeletedZone:
            return true
        case .partialFailure:
            return error.partialErrorsByItemID?.values.contains(where: isMissingZoneError) == true
        default:
            return false
        }
    }

    private var container: CKContainer { CKContainer(identifier: CloudKitLocationSync.containerIdentifier) }

    func sync(
        config: PairConfiguration,
        localSessions: [EncounterSession],
        journalStore: JournalStore,
        peerSyncStore: PartnerSyncStore,
        context: PairSpaceContext?,
        pairSpace: CloudKitPairSpace,
        onPendingWithdrawal: @escaping @MainActor @Sendable (CyclePreferences) -> Void,
        isPairActive: @escaping @MainActor @Sendable () -> Bool = { true }
    ) async -> HistorySyncOutcome {
        let backend: SyncStorageBackend = switch context?.scope {
        case .privateDB: .privateZone
        case .sharedDB: .sharedZone
        case nil: .publicFallback
        }
        guard config.sharedSecret.count == 32, config.keyEpoch >= 1 else {
            return HistorySyncOutcome(state: .failed(OHText("ペア設定が不正です", "配對設定無效")), backend: backend)
        }

        var appliedJournal: JournalSnapshot?
        var appliedPeerSessions: [SyncedPeerSession]?
        var peerRecordDetected = false
        var peerConfirmedRemoved = false
        var recoveredOwnSessions: [EncounterSession] = []
        var didApplyRemoteChanges = false
        let state: HistorySyncState
        var invalidateContext = false
        let zoneObsKey = Self.zoneObservationKey(for: config)
        let peerObsKey = Self.observedPeerKey(for: config)
        do {
            guard try await container.accountStatus() == .available else {
                return HistorySyncOutcome(state: .unavailable(Self.signInMessage), backend: backend)
            }

            let publicDatabase = container.publicCloudDatabase
            let targetDatabase = context.map { pairSpace.database(for: $0.scope) } ?? publicDatabase
            let peerName = PartnerPayloadCipher.journalRecordName(for: config, role: config.localRole.opposite)
            let ownName = PartnerPayloadCipher.journalRecordName(for: config, role: config.localRole)
            let peerID = CKRecord.ID(recordName: peerName, zoneID: context?.zoneID ?? .default)
            let ownID = CKRecord.ID(recordName: ownName, zoneID: context?.zoneID ?? .default)
            let legacyOwnID = CKRecord.ID(recordName: ownName)
            var canRetry = true

            while true {
                guard !Task.isCancelled, await isPairActive() else { return HistorySyncOutcome(state: .idle, backend: backend) }
                let fetched = try await targetDatabase.records(for: [peerID, ownID])
                try Task.checkCancellation()
                let ownRecord = try CloudKitPairSpace.record(from: fetched[ownID])
                let peerRole = config.localRole.opposite
                let zonePeer = Self.fetchedEnvelope(fetched[peerID], config: config, role: peerRole)
                let zoneOwn = Self.envelope(from: ownRecord, config: config, role: config.localRole)
                var legacyPeer = EnvelopeDecodeResult.missing
                var legacyOwn = EnvelopeDecodeResult.missing
                var legacyOwnRecord: CKRecord?
                if context != nil {
                    let publicPeerID = CKRecord.ID(recordName: peerName)
                    do {
                        let copies = try await publicDatabase.records(for: [publicPeerID, legacyOwnID])
                        legacyPeer = Self.fetchedEnvelope(copies[publicPeerID], config: config, role: peerRole)
                        legacyOwnRecord = try? CloudKitPairSpace.record(from: copies[legacyOwnID])
                        legacyOwn = Self.fetchedEnvelope(copies[legacyOwnID], config: config, role: config.localRole)
                    } catch {
                        // The zone can still accept a withdrawal while public reads are unavailable.
                        try Task.checkCancellation()
                        legacyPeer = .unreadable
                        legacyOwn = .unreadable
                    }
                }
                let peerInZone = context != nil && zonePeer.value != nil
                if peerInZone || (context != nil && ownRecord != nil) {
                    UserDefaults.standard.set(true, forKey: zoneObsKey)
                }
                let peerEnvelope = zonePeer.value ?? legacyPeer.value
                if peerEnvelope != nil { UserDefaults.standard.set(true, forKey: peerObsKey) }
                let previous = zoneOwn.value
                let remoteOwnEnvelope = previous ?? legacyOwn.value
                let remoteOwnSlot = SyncedCycleData.preferredSlot(in: zoneOwn.value, legacy: legacyOwn.value,
                                                                 sender: config.localRole, pairID: config.pairID, omissionClearsCache: false)
                let remotePeerSlot = SyncedCycleData.preferredSlot(in: zonePeer.value, legacy: legacyPeer.value,
                                                                  sender: peerRole, pairID: config.pairID)
                let hasLegacyCopy = legacyOwnRecord != nil || legacyOwn.value != nil || legacyOwn.isUnreadable
                let peerReadable = !zonePeer.isUnreadable && !legacyPeer.isUnreadable
                let prep = try await MainActor.run { () -> (JournalSnapshot, [SyncedPeerSession]?, Bool, Bool, Date, Bool)? in
                    guard !Task.isCancelled, isPairActive() else { return nil }
                    _ = try journalStore.claimUnscopedEntries(for: config.pairID)
                    var changed = false
                    var prefs = (try? CyclePreferences.load(in: journalStore.directory)) ?? CyclePreferences()
                    let initialConsentUpdatedAt = prefs.consentUpdatedAt
                    let initialShares = prefs.shares(with: config.pairID)
                    if !zoneOwn.isUnreadable {
                        let local = try journalStore.load().roleCycles[config.localRole.shortCode]
                        if let remote = remoteOwnSlot, remote.withdrawsConsent(lastDecision: prefs.consentUpdatedAt) {
                            if prefs.sharingPairID != nil || prefs.consentUpdatedAt != remote.updatedAt {
                                prefs.sharingPairID = nil
                                prefs.consentUpdatedAt = remote.updatedAt
                                try prefs.save(in: journalStore.directory)
                                onPendingWithdrawal(prefs)
                            }
                        }
                        let desired = prefs.shares(with: config.pairID) ? prefs.profile : nil
                        let upload = SyncedCycleData.outbound(pairID: config.pairID,
                                                             consentUpdatedAt: prefs.consentUpdatedAt,
                                                             profile: desired, local: local, remote: remoteOwnSlot)
                        if let upload, !upload.isSharingEnabled,
                           local != upload || previous?.journal.roleCycles[config.localRole.shortCode] != upload
                               || hasLegacyCopy || Self.needsLegacyCleanup(for: config) {
                            onPendingWithdrawal(prefs)
                        }
                        if local != upload {
                            try journalStore.replaceCycleSlot(for: config.localRole, with: upload)
                            changed = true
                        }
                        if var ownJournal = remoteOwnEnvelope?.journal.stampingUnscoped(with: config.pairID) {
                            ownJournal.roleCycles = [:]
                            changed = try journalStore.mergeRemote(ownJournal).didChange || changed
                        }
                    }
                    let currentSnapshot = try journalStore.load()
                    let hadCachedPeerProfile = currentSnapshot.profile(for: config.localRole.opposite) != nil
                    let migratedToZone = UserDefaults.standard.bool(forKey: zoneObsKey)
                    let previouslyObservedPeer = UserDefaults.standard.bool(forKey: peerObsKey)
                        || migratedToZone
                        || hadCachedPeerProfile
                        || currentSnapshot.roleCycles[peerRole.shortCode]?.isSharingEnabled == true

                    var peerSessions: [SyncedPeerSession]?
                    var confirmedRemovedInPass = false
                    if let peerEnvelope {
                        let previousCache = try peerSyncStore.load()
                        let cache = try peerSyncStore.savePeerSessions(
                            pairID: config.pairID,
                            peerRole: config.localRole.opposite,
                            sessions: peerEnvelope.bleSessions,
                            now: .now
                        )
                        let previousSessions = previousCache?.pairID == config.pairID
                            && previousCache?.peerRole == cache.peerRole ? previousCache?.sessions ?? [] : []
                        peerSessions = cache.sessions
                        var remoteJournal = peerEnvelope.journal.stampingUnscoped(with: config.pairID)
                        remoteJournal.roleCycles = [:]
                        if peerReadable {
                            remoteJournal.roleCycles[peerRole.shortCode] = remotePeerSlot
                            if remotePeerSlot == nil, currentSnapshot.roleCycles[peerRole.shortCode]?.isSharingEnabled == true {
                                try journalStore.replaceCycleSlot(for: peerRole, with: nil)
                                changed = true
                            }
                        } else if let remotePeerSlot, !remotePeerSlot.isSharingEnabled {
                            remoteJournal.roleCycles[peerRole.shortCode] = remotePeerSlot
                        }
                        remoteJournal.roleProfiles.removeValue(forKey: config.localRole.shortCode)
                        let merged = try journalStore.mergeRemote(remoteJournal)
                        changed = changed || previousSessions != cache.sessions || merged.didChange
                    } else if peerReadable, previouslyObservedPeer, context != nil || !migratedToZone {
                        // A clean fetch confirmed neither zone nor public DB contains the partner record:
                        // revoke any cached partner Plus grant and overwrite older own envelopes.
                        if currentSnapshot.roleCycles[config.localRole.opposite.shortCode]?.isSharingEnabled == true {
                            _ = try journalStore.replaceCycleSlot(for: config.localRole.opposite, with: nil)
                            changed = true
                        }
                        let beforeRevoke = currentSnapshot.profile(for: config.localRole.opposite)?.plusEntitlement?.isActive
                        _ = try journalStore.revokeRolePlusEntitlement(role: config.localRole.opposite)
                        if beforeRevoke == true {
                            changed = true
                        }
                        confirmedRemovedInPass = true
                    }
                    return (try journalStore.load(), peerSessions, changed, confirmedRemovedInPass, initialConsentUpdatedAt, initialShares)
                }
                guard let (journal, peerSessions, changed, confirmedRemovedInPass, initialConsentUpdatedAt, initialShares) = prep else {
                    return HistorySyncOutcome(state: .idle, backend: backend)
                }
                appliedJournal = journal
                appliedPeerSessions = peerSessions ?? appliedPeerSessions
                peerRecordDetected = peerRecordDetected || peerEnvelope != nil
                if peerEnvelope != nil {
                    peerConfirmedRemoved = false
                } else if confirmedRemovedInPass {
                    peerConfirmedRemoved = true
                    UserDefaults.standard.set(false, forKey: zoneObsKey)
                    UserDefaults.standard.set(false, forKey: peerObsKey)
                }
                didApplyRemoteChanges = didApplyRemoteChanges || changed

                // Replacing an unreadable owner envelope could erase unrelated journal history.
                // Partner withdrawals above have already been applied to `appliedJournal`.
                guard !zoneOwn.isUnreadable else { throw CocoaError(.fileReadCorruptFile) }

                let bleMerge = PartnerSyncMerger.mergeOwnBLESessions(
                    local: localSessions + recoveredOwnSessions,
                    remote: remoteOwnEnvelope?.bleSessions ?? [],
                    pairID: config.pairID
                )
                recoveredOwnSessions += bleMerge.missingLocal
                var scopedJournal = journal.scoped(to: config.pairID)
                scopedJournal.retainCycleSlot(of: config.localRole, for: config.pairID)
                let migratedToZone = UserDefaults.standard.bool(forKey: zoneObsKey)
                // If this pair already migrated to a shared zone and we are currently stuck on
                // public DB fallback, do not republish an ON cycle slot into public DB where a
                // zone withdrawal cannot be observed.
                if context == nil, migratedToZone,
                   scopedJournal.roleCycles[config.localRole.shortCode]?.isSharingEnabled == true {
                    scopedJournal.roleCycles.removeValue(forKey: config.localRole.shortCode)
                }
                let ownSlot = scopedJournal.roleCycles[config.localRole.shortCode]
                if legacyOwn.isUnreadable, ownSlot?.isSharingEnabled != false { throw CocoaError(.fileReadCorruptFile) }
                let localEnvelope = PartnerSyncEnvelope(
                    pairID: config.pairID, senderRole: config.localRole,
                    bleSessions: bleMerge.outbound, journal: scopedJournal
                )

                // A sync triggered by a silent push publishes only when the content changes.
                if try !Self.hasSameContent(previous, as: localEnvelope) {
                    let record = ownRecord ?? CKRecord(recordType: Self.recordType, recordID: ownID)
                    record["payload"] = try PartnerPayloadCipher.encrypt(localEnvelope, using: config) as CKRecordValue
                    record["updatedAt"] = localEnvelope.updatedAt as CKRecordValue
                    record["schemaVersion"] = NSNumber(value: PartnerSyncEnvelope.currentSchemaVersion)
                    guard await isPairActive() else { return HistorySyncOutcome(state: .idle, backend: backend) }
                    // The owner can withdraw consent while this envelope is being prepared.
                    if let slot = ownSlot, slot.isSharingEnabled {
                        let consent = try CyclePreferences.load(in: journalStore.directory)
                        let consentChanged = consent.consentUpdatedAt != initialConsentUpdatedAt
                            || consent.shares(with: config.pairID) != initialShares
                        let localOverridesSlot = !consent.shares(with: config.pairID)
                            && slot.decisionDate <= consent.consentUpdatedAt
                        guard !consentChanged, !localOverridesSlot,
                              try journalStore.load().roleCycles[config.localRole.shortCode] == slot else {
                            // Rebuild and encrypt a withdrawal from the persisted decision.
                            continue
                        }
                    }
                    do {
                        try await CloudKitPairSpace.saveRecords(
                            [record], savePolicy: .ifServerRecordUnchanged, in: targetDatabase
                        )
                        if context != nil {
                            UserDefaults.standard.set(true, forKey: zoneObsKey)
                        }
                    } catch where canRetry && CloudKitPairSpace.isServerRecordChanged(error) {
                        canRetry = false
                        continue
                    }
                }
                guard await isPairActive() else { return HistorySyncOutcome(state: .idle, backend: backend) }
                // If consent changed in flight, publish the withdrawal before acknowledging this pass.
                if let slot = ownSlot, slot.isSharingEnabled {
                    let latestConsent = try CyclePreferences.load(in: journalStore.directory)
                    if !latestConsent.shares(with: config.pairID) && slot.decisionDate <= latestConsent.consentUpdatedAt {
                        continue
                    }
                }
                let cleanupKey = Self.cleanupKey(for: config)
                let withdrawing = ownSlot?.isSharingEnabled == false
                let savedWithdrawal = withdrawing && previous?.journal.roleCycles[config.localRole.shortCode] != ownSlot
                let needsCleanup = savedWithdrawal || (hasLegacyCopy && (peerInZone || withdrawing))
                    || Self.needsLegacyCleanup(for: config)
                if context != nil, needsCleanup {
                    UserDefaults.standard.set(true, forKey: cleanupKey)
                    if withdrawing {
                        // Overwrite any legacy public DB copy with the withdrawal using optimistic locking
                        // instead of blind deletion, so a concurrent withdrawal written to public DB can never be lost
                        // and public-only fallback peers still observe the withdrawal.
                        if let legacyRecord = legacyOwnRecord {
                            let legacySlot = legacyOwn.value?.journal.roleCycles[config.localRole.shortCode]
                            if legacySlot != ownSlot {
                                legacyRecord["payload"] = try PartnerPayloadCipher.encrypt(localEnvelope, using: config) as CKRecordValue
                                legacyRecord["updatedAt"] = localEnvelope.updatedAt as CKRecordValue
                                legacyRecord["schemaVersion"] = NSNumber(value: PartnerSyncEnvelope.currentSchemaVersion)
                                do {
                                    try await CloudKitPairSpace.saveRecords(
                                        [legacyRecord], savePolicy: .ifServerRecordUnchanged, in: publicDatabase
                                    )
                                } catch where canRetry && CloudKitPairSpace.isServerRecordChanged(error) {
                                    canRetry = false
                                    continue
                                }
                            }
                        } else if legacyOwn.isUnreadable {
                            // Unreadable legacy copy on public DB: keep cleanup pending until readable or replaced.
                            throw CocoaError(.fileReadCorruptFile)
                        }
                        UserDefaults.standard.removeObject(forKey: cleanupKey)
                    } else if peerInZone, let legacyRecord = legacyOwnRecord,
                              let legacyDecoded = legacyOwn.value,
                              legacyDecoded.journal.roleCycles[config.localRole.shortCode]?.isSharingEnabled != false {
                        // Replace legacy public copy safely with optimistic locking (no blind delete that could erase a concurrent withdrawal).
                        var strippedEnvelope = localEnvelope
                        var strippedJournal = strippedEnvelope.journal
                        strippedJournal.roleCycles.removeValue(forKey: config.localRole.shortCode)
                        strippedEnvelope = PartnerSyncEnvelope(
                            schemaVersion: strippedEnvelope.schemaVersion,
                            pairID: strippedEnvelope.pairID,
                            senderRole: strippedEnvelope.senderRole,
                            updatedAt: strippedEnvelope.updatedAt,
                            bleSessions: strippedEnvelope.bleSessions,
                            journal: strippedJournal
                        )
                        if legacyDecoded.journal.roleCycles[config.localRole.shortCode]?.isSharingEnabled == true {
                            legacyRecord["payload"] = try PartnerPayloadCipher.encrypt(strippedEnvelope, using: config) as CKRecordValue
                            legacyRecord["updatedAt"] = strippedEnvelope.updatedAt as CKRecordValue
                            legacyRecord["schemaVersion"] = NSNumber(value: PartnerSyncEnvelope.currentSchemaVersion)
                            do {
                                try await CloudKitPairSpace.saveRecords(
                                    [legacyRecord], savePolicy: .ifServerRecordUnchanged, in: publicDatabase
                                )
                            } catch where canRetry && CloudKitPairSpace.isServerRecordChanged(error) {
                                canRetry = false
                                continue
                            }
                        }
                        UserDefaults.standard.removeObject(forKey: cleanupKey)
                    } else if !hasLegacyCopy {
                        UserDefaults.standard.removeObject(forKey: cleanupKey)
                    }
                }
                guard peerReadable else { throw CocoaError(.fileReadCorruptFile) }
                break
            }

            let peerCount = appliedPeerSessions?.count
                ?? (try? peerSyncStore.load())?.sessions.count(where: { $0.pairID == config.pairID })
                ?? 0
            state = .synced(.now, peerSessions: peerCount)
        } catch {
            invalidateContext = CloudKitPairSpace.isZoneOrAuthInvalidation(error)
            if !Task.isCancelled, await isPairActive(), context?.scope == .sharedDB, Self.isMissingZoneError(error) {
                let previouslyObserved = UserDefaults.standard.bool(forKey: peerObsKey)
                    || UserDefaults.standard.bool(forKey: zoneObsKey)
                    || (try? journalStore.load())?.profile(for: config.localRole.opposite)?.plusEntitlement?.isActive == true
                if previouslyObserved {
                    peerConfirmedRemoved = true
                    UserDefaults.standard.set(false, forKey: zoneObsKey)
                    UserDefaults.standard.set(false, forKey: peerObsKey)
                    let revoked = try? await MainActor.run { () -> JournalSnapshot? in
                        guard !Task.isCancelled, isPairActive() else { return nil }
                        if try journalStore.load().roleCycles[config.localRole.opposite.shortCode]?.isSharingEnabled == true {
                            _ = try journalStore.replaceCycleSlot(for: config.localRole.opposite, with: nil)
                        }
                        return try journalStore.revokeRolePlusEntitlement(role: config.localRole.opposite)
                    }
                    if let revoked {
                        appliedJournal = revoked
                        didApplyRemoteChanges = true
                    }
                }
            }
            switch (error as? CKError)?.code {
            case .notAuthenticated:
                state = .unavailable(Self.signInMessage)
            case .networkUnavailable, .networkFailure:
                state = .failed(OHText("オフラインのため次回自動リトライします", "目前離線，稍後會自動重試"))
            default:
                state = .failed(error.localizedDescription)
            }
        }
        return HistorySyncOutcome(
            state: state, journal: appliedJournal, peerSessions: appliedPeerSessions,
            peerRecordDetected: peerRecordDetected, peerConfirmedRemoved: peerConfirmedRemoved,
            backend: backend, recoveredOwnSessions: recoveredOwnSessions,
            didApplyRemoteChanges: didApplyRemoteChanges || !recoveredOwnSessions.isEmpty,
            invalidateContext: invalidateContext
        )
    }

    private enum EnvelopeDecodeResult {
        case missing, decoded(PartnerSyncEnvelope), unreadable

        var value: PartnerSyncEnvelope? {
            if case let .decoded(value) = self { return value }
            return nil
        }

        var isUnreadable: Bool {
            if case .unreadable = self { return true }
            return false
        }
    }

    private static func fetchedEnvelope(_ result: Result<CKRecord, any Error>?, config: PairConfiguration,
                                        role: PeerRole) -> EnvelopeDecodeResult {
        do { return envelope(from: try CloudKitPairSpace.record(from: result), config: config, role: role) }
        catch { return .unreadable }
    }

    private static func envelope(from record: CKRecord?, config: PairConfiguration, role: PeerRole) -> EnvelopeDecodeResult {
        guard let record else { return .missing }
        guard let payload = record["payload"] as? Data,
              let envelope = try? PartnerPayloadCipher.decrypt(payload, using: config),
              envelope.pairID == config.pairID, envelope.senderRole == role else { return .unreadable }
        return .decoded(envelope)
    }

    private static func hasSameContent(_ previous: PartnerSyncEnvelope?, as local: PartnerSyncEnvelope) throws -> Bool {
        guard let previous, previous.schemaVersion == local.schemaVersion else { return false }
        if previous.journal == local.journal, previous.bleSessions == local.bleSessions { return true }
        // Cloud payloads round dates to the precision of seconds-since-1970 encoding.
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let normalized = try decoder.decode(PartnerSyncEnvelope.self, from: encoder.encode(local))
        return previous.journal == normalized.journal && previous.bleSessions == normalized.bleSessions
    }

    func purgeOwnRecord(
        config: PairConfiguration, context: PairSpaceContext?, pairSpace: CloudKitPairSpace
    ) async -> Bool {
        guard config.sharedSecret.count == 32, config.keyEpoch >= 1 else { return false }
        do {
            guard try await container.accountStatus() == .available else { return false }
            let name = PartnerPayloadCipher.journalRecordName(for: config, role: config.localRole)
            let zones = try await pairSpace.resolvePurgeZones(for: config, cachedContext: context)
            for (scope, zoneID) in zones {
                let id = CKRecord.ID(recordName: name, zoneID: zoneID)
                try await CloudKitPairSpace.deleteRecords([id], in: pairSpace.database(for: scope))
            }
            try await CloudKitPairSpace.deleteRecords([CKRecord.ID(recordName: name)], in: container.publicCloudDatabase)
            return true
        } catch {
            return false
        }
    }
}
