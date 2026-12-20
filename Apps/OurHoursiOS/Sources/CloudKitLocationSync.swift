import CloudKit
import CryptoKit
import Foundation
import OurHoursCore

enum LocationSyncState: Sendable, Equatable {
    case idle
    case syncing
    case synced(Date, peerDays: Int)
    case unavailable(String)
    case failed(String)
}

enum LocationSyncMode: Sendable, Equatable {
    case incremental
    case full
}

struct LocationSyncOutcome: Sendable {
    let state: LocationSyncState
    let didApplyRemoteChanges: Bool
    let didUploadLocalChanges: Bool
    let invalidateContext: Bool
    let storageScopeKey: String?

    init(
        state: LocationSyncState,
        didApplyRemoteChanges: Bool = false,
        didUploadLocalChanges: Bool = false,
        invalidateContext: Bool = false,
        storageScopeKey: String? = nil
    ) {
        self.state = state
        self.didApplyRemoteChanges = didApplyRemoteChanges
        self.didUploadLocalChanges = didUploadLocalChanges
        self.invalidateContext = invalidateContext
        self.storageScopeKey = storageScopeKey
    }
}

actor CloudKitLocationSync {
    static let containerIdentifier = "iCloud.io.github.inazumimakoto.OurHours"
    private static let recordType = "PairDayPresence"

    private var container: CKContainer { CKContainer(identifier: Self.containerIdentifier) }

    static func storageScopeKey(for context: PairSpaceContext?, config: PairConfiguration) -> String {
        let pairKey = pairDigestKey(for: config)
        guard let context else { return "public.\(pairKey)" }
        let scope = context.scope == .privateDB ? "private" : "shared"
        return "\(scope).\(context.zoneID.zoneName).\(context.zoneID.ownerName).\(pairKey)"
    }

    private static func pairDigestKey(for config: PairConfiguration) -> String {
        "\(config.pairID.uuidString).\(config.localRole.shortCode).e\(config.keyEpoch)"
    }

    private static func uploadedDigestsKey(for config: PairConfiguration, scopeKey: String) -> String {
        "ourhours.locationUploadedDigests.\(pairDigestKey(for: config)).\(scopeKey)"
    }

    private static func lastStorageScopeKey(for config: PairConfiguration) -> String {
        "ourhours.locationLastStorageScope.\(pairDigestKey(for: config))"
    }

    private static func digestRegistryKey(for config: PairConfiguration) -> String {
        "ourhours.locationDigestRegistry.\(config.pairID.uuidString)"
    }

    private static func ownLegacyCheckedKey(for config: PairConfiguration) -> String {
        "ourhours.locationOwnLegacyChecked.\(pairDigestKey(for: config))"
    }

    private static func observationKey(for config: PairConfiguration) -> String {
        "ourhours.locationPeerInZone.\(PairSpaceCrypto.zoneName(for: config))"
    }

    private static func contentDigest(for bucket: DayLocationBucket) throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return try SHA256.hash(data: encoder.encode(bucket)).map { String(format: "%02x", $0) }.joined()
    }

    func dirtyLocalDayKeys(
        config: PairConfiguration, store: LocationTimelineStore, context: PairSpaceContext? = nil,
        now: Date = .now
    ) -> [String] {
        guard let buckets = try? store.load().localBuckets else { return [] }
        let scopeKey = (context == nil ? UserDefaults.standard.string(forKey: Self.lastStorageScopeKey(for: config)) : nil)
            ?? Self.storageScopeKey(for: context, config: config)
        let days = LocationDayKey.recentUTCDayKeys(endingAt: now, days: LocationTimelineStore.retentionDays)
        return Self.dirtyDayKeys(in: buckets, days: days, config: config, scopeKey: scopeKey)
    }

    private static func dirtyDayKeys(
        in buckets: [String: DayLocationBucket], days: [String], config: PairConfiguration, scopeKey: String
    ) -> [String] {
        let key = uploadedDigestsKey(for: config, scopeKey: scopeKey)
        let digests = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        return days.filter { day in
            guard let bucket = buckets[day], !bucket.isEmpty, bucket.role == config.localRole else { return false }
            guard let digest = try? Self.contentDigest(for: bucket) else { return true }
            return digest != digests[day]
        }
    }

    func hasPendingLocalUploads(
        config: PairConfiguration, store: LocationTimelineStore, context: PairSpaceContext? = nil
    ) -> Bool {
        !dirtyLocalDayKeys(config: config, store: store, context: context).isEmpty
    }

    @MainActor
    static func clearLocalSyncState(for config: PairConfiguration) {
        let defaults = UserDefaults.standard
        let registryKey = digestRegistryKey(for: config)
        let prefix = "ourhours.locationUploadedDigests.\(pairDigestKey(for: config))."
        let keys = defaults.stringArray(forKey: registryKey) ?? []
        for key in keys where key.hasPrefix(prefix) { defaults.removeObject(forKey: key) }
        let remainingKeys = keys.filter { !$0.hasPrefix(prefix) }
        if remainingKeys.isEmpty {
            defaults.removeObject(forKey: registryKey)
        } else {
            defaults.set(remainingKeys, forKey: registryKey)
        }
        defaults.removeObject(forKey: lastStorageScopeKey(for: config))
        defaults.removeObject(forKey: ownLegacyCheckedKey(for: config))
        defaults.removeObject(forKey: observationKey(for: config))
        defaults.removeObject(forKey: "ourhours.locationUploadedDigests.\(config.pairID.uuidString).\(config.localRole.shortCode)")
        defaults.removeObject(forKey: "ourhours.locationOwnLegacyChecked.\(PairSpaceCrypto.zoneName(for: config))")
    }

    static func matchingUTCDayKeys(
        forRecordNames names: Set<String>, config: PairConfiguration, role: PeerRole, now: Date = .now
    ) -> Set<String> {
        guard !names.isEmpty else { return [] }
        let days = LocationDayKey.recentUTCDayKeys(endingAt: now, days: LocationTimelineStore.retentionDays)
        return Set(days.filter { day in
            names.contains(LocationPayloadCipher.dayRecordName(for: config, role: role, utcDayKey: day))
        })
    }

    func sync(
        config: PairConfiguration,
        store: LocationTimelineStore,
        context: PairSpaceContext?,
        pairSpace: CloudKitPairSpace,
        mode: LocationSyncMode = .full,
        extraPeerDays: Set<String> = [],
        isPairActive: @escaping @MainActor @Sendable () -> Bool = { true }
    ) async -> LocationSyncOutcome {
        guard config.sharedSecret.count == 32, config.keyEpoch >= 1 else {
            return LocationSyncOutcome(state: .failed(OHText("ペア設定が不正です", "配對設定無效")))
        }

        let signInMessage = OHText("iCloud にサインインすると相手と位置補完を同期できます", "登入 iCloud 即可和另一半同步用於補足紀錄的位置資料")
        var didApplyRemoteChanges = false
        var didUploadLocalChanges = false
        do {
            guard !Task.isCancelled, await isPairActive() else { return LocationSyncOutcome(state: .idle) }
            guard try await container.accountStatus() == .available else {
                return LocationSyncOutcome(state: .unavailable(signInMessage))
            }

            let now = Date.now
            let recentRetentionKeys = LocationDayKey.recentUTCDayKeys(endingAt: now, days: LocationTimelineStore.retentionDays)
            let retentionKeys = Set(recentRetentionKeys)
            let scopeKey = Self.storageScopeKey(for: context, config: config)
            let dirtyKeys = mode == .incremental
                ? try Self.dirtyDayKeys(in: store.load().localBuckets, days: recentRetentionKeys, config: config, scopeKey: scopeKey)
                : []
            let recentPeerKeys = LocationDayKey.recentUTCDayKeys(endingAt: now, days: 2)
            let incrementalPeerKeys = Set(recentPeerKeys + dirtyKeys).union(extraPeerDays)
            let fetchOwnKeys = mode == .full ? recentRetentionKeys : dirtyKeys
            let fetchPeerKeys = mode == .full ? recentRetentionKeys : recentRetentionKeys.filter(incrementalPeerKeys.contains)

            let publicDatabase = container.publicCloudDatabase
            let database = context.map { pairSpace.database(for: $0.scope) } ?? publicDatabase
            let zoneID = context?.zoneID ?? .default
            let ownIDs = fetchOwnKeys.map { Self.recordID(for: config, role: config.localRole, day: $0, zoneID: zoneID) }
            let peerRole = config.localRole.opposite
            let peerIDs = fetchPeerKeys.map { Self.recordID(for: config, role: peerRole, day: $0, zoneID: zoneID) }
            let digestsKey = Self.uploadedDigestsKey(for: config, scopeKey: scopeKey)
            let ownLegacyCheckedKey = Self.ownLegacyCheckedKey(for: config)
            let observationKey = Self.observationKey(for: config)
            let canCheckLegacy = mode == .full && context != nil
            let shouldCheckOwnLegacy = canCheckLegacy && !UserDefaults.standard.bool(forKey: ownLegacyCheckedKey)
            let shouldCheckPeerLegacy = canCheckLegacy && !UserDefaults.standard.bool(forKey: observationKey)
            var legacyOwnBuckets: [String: DayLocationBucket]?
            var legacyPeerBuckets: [String: DayLocationBucket]?
            var canRetry = true

            while true {
                guard !Task.isCancelled, await isPairActive() else { return LocationSyncOutcome(state: .idle) }
                let fetched = try await database.records(for: ownIDs + peerIDs)
                let ownRecords = try Self.records(for: ownIDs, from: fetched)
                let peerRecords = try Self.records(for: peerIDs, from: fetched)
                let existingOwnBuckets = Self.buckets(
                    from: ownRecords, ids: ownIDs, days: fetchOwnKeys, role: config.localRole, config: config
                )
                let existingPeerBuckets = Self.buckets(
                    from: peerRecords, ids: peerIDs, days: fetchPeerKeys, role: peerRole, config: config
                )

                if shouldCheckOwnLegacy, legacyOwnBuckets == nil {
                    guard !Task.isCancelled, await isPairActive() else { return LocationSyncOutcome(state: .idle) }
                    legacyOwnBuckets = try await fetchLegacyBuckets(
                        days: recentRetentionKeys, role: config.localRole, config: config, in: publicDatabase
                    )
                }
                if shouldCheckPeerLegacy, legacyPeerBuckets == nil {
                    guard !Task.isCancelled, await isPairActive() else { return LocationSyncOutcome(state: .idle) }
                    legacyPeerBuckets = try await fetchLegacyBuckets(
                        days: recentRetentionKeys, role: peerRole, config: config, in: publicDatabase
                    )
                }

                let ownBuckets = existingOwnBuckets.merging(legacyOwnBuckets ?? [:]) { current, legacy in
                    current.merged(with: legacy)
                }
                let peerBuckets = existingPeerBuckets.merging(legacyPeerBuckets ?? [:]) { current, legacy in
                    current.merged(with: legacy)
                }
                let prep = try await MainActor.run { () -> (LocationTimelineSnapshot, Bool)? in
                    guard !Task.isCancelled, isPairActive() else { return nil }
                    let ownMerge = try store.mergeRemoteOwnBuckets(ownBuckets, role: config.localRole, now: now)
                    let peerChanged = peerBuckets.contains { ownMerge.snapshot.peerBuckets[$0.key] != $0.value }
                    let updated = peerChanged ? try store.replacePeerBuckets(peerBuckets, now: now) : ownMerge.snapshot
                    let remoteChanged = ownMerge.didChange || peerChanged
                    if mode == .full || remoteChanged || !dirtyKeys.isEmpty {
                        return (try store.recomputeMatches(pairID: config.pairID, now: now), remoteChanged)
                    }
                    return (updated, remoteChanged)
                }
                guard let (snapshot, changed) = prep else { return LocationSyncOutcome(state: .idle) }
                didApplyRemoteChanges = didApplyRemoteChanges || changed

                var uploads: [String: (record: CKRecord, digest: String)] = [:]
                var confirmedDigests: [String: String] = [:]
                for (day, id) in zip(fetchOwnKeys, ownIDs) {
                    guard let bucket = snapshot.localBuckets[day], !bucket.isEmpty, bucket.role == config.localRole else { continue }
                    let digest = try Self.contentDigest(for: bucket)
                    if try Self.hasSameContent(existingOwnBuckets[day], as: bucket) {
                        confirmedDigests[day] = digest
                        continue
                    }
                    let record = ownRecords[id] ?? CKRecord(recordType: Self.recordType, recordID: id)
                    record["payload"] = try LocationPayloadCipher.encrypt(bucket, using: config) as CKRecordValue
                    record["updatedAt"] = bucket.updatedAt as CKRecordValue
                    record["schemaVersion"] = NSNumber(value: 1)
                    uploads[day] = (record, digest)
                }

                guard !Task.isCancelled, await isPairActive() else { return LocationSyncOutcome(state: .idle) }
                var saveError: (any Error)?
                if !uploads.isEmpty {
                    do {
                        let results = try await database.modifyRecords(
                            saving: uploads.values.map(\.record), deleting: [],
                            savePolicy: .ifServerRecordUnchanged, atomically: false
                        )
                        for (day, upload) in uploads {
                            do {
                                guard let result = results.saveResults[upload.record.recordID] else {
                                    throw CloudKitPairSpaceError.missingResult
                                }
                                _ = try result.get()
                                didUploadLocalChanges = true
                                confirmedDigests[day] = upload.digest
                            } catch {
                                if saveError == nil || CloudKitPairSpace.isZoneOrAuthInvalidation(error) ||
                                    (CloudKitPairSpace.isServerRecordChanged(error) &&
                                     saveError.map(CloudKitPairSpace.isZoneOrAuthInvalidation) != true) {
                                    saveError = error
                                }
                            }
                        }
                    } catch {
                        saveError = error
                    }
                }

                let savedDigests = confirmedDigests
                let didFinishLegacyCheck = shouldCheckOwnLegacy && saveError == nil
                let didObservePeer = canCheckLegacy && !existingPeerBuckets.isEmpty
                let succeeded = saveError == nil
                let stillActive = await MainActor.run {
                    guard !Task.isCancelled, isPairActive() else { return false }
                    let defaults = UserDefaults.standard
                    let previous = defaults.dictionary(forKey: digestsKey) as? [String: String] ?? [:]
                    var current = previous.filter { retentionKeys.contains($0.key) }
                    for day in fetchOwnKeys { current[day] = savedDigests[day] }
                    if current != previous {
                        let registryKey = Self.digestRegistryKey(for: config)
                        var keys = defaults.stringArray(forKey: registryKey) ?? []
                        if !keys.contains(digestsKey) {
                            keys.append(digestsKey)
                            defaults.set(keys, forKey: registryKey)
                        }
                        defaults.set(current, forKey: digestsKey)
                    }
                    if succeeded { defaults.set(scopeKey, forKey: Self.lastStorageScopeKey(for: config)) }
                    if didFinishLegacyCheck { defaults.set(true, forKey: ownLegacyCheckedKey) }
                    if didObservePeer { defaults.set(true, forKey: observationKey) }
                    return true
                }
                guard stillActive else { return LocationSyncOutcome(state: .idle) }
                if let saveError {
                    if canRetry && CloudKitPairSpace.isServerRecordChanged(saveError) {
                        canRetry = false
                        continue
                    }
                    throw saveError
                }

                return LocationSyncOutcome(
                    state: .synced(.now, peerDays: snapshot.peerBuckets.count),
                    didApplyRemoteChanges: didApplyRemoteChanges,
                    didUploadLocalChanges: didUploadLocalChanges,
                    storageScopeKey: scopeKey
                )
            }
        } catch {
            let state: LocationSyncState
            switch (error as? CKError)?.code {
            case .notAuthenticated:
                state = .unavailable(signInMessage)
            case .networkUnavailable, .networkFailure:
                state = .failed(OHText("オフラインのため次回自動リトライします", "目前離線，稍後會自動重試"))
            default:
                state = .failed(error.localizedDescription)
            }
            return LocationSyncOutcome(
                state: state, didApplyRemoteChanges: didApplyRemoteChanges, didUploadLocalChanges: didUploadLocalChanges,
                invalidateContext: CloudKitPairSpace.isZoneOrAuthInvalidation(error)
            )
        }
    }

    private func fetchLegacyBuckets(
        days: [String], role: PeerRole, config: PairConfiguration, in database: CKDatabase
    ) async throws -> [String: DayLocationBucket] {
        let ids = days.map { Self.recordID(for: config, role: role, day: $0, zoneID: .default) }
        let fetched = try await database.records(for: ids)
        return Self.buckets(from: try Self.records(for: ids, from: fetched), ids: ids, days: days, role: role, config: config)
    }

    private static func records(
        for ids: [CKRecord.ID], from fetched: [CKRecord.ID: Result<CKRecord, any Error>]
    ) throws -> [CKRecord.ID: CKRecord] {
        var records: [CKRecord.ID: CKRecord] = [:]
        for id in ids {
            records[id] = try CloudKitPairSpace.record(from: fetched[id])
        }
        return records
    }

    private static func buckets(
        from records: [CKRecord.ID: CKRecord], ids: [CKRecord.ID], days: [String], role: PeerRole, config: PairConfiguration
    ) -> [String: DayLocationBucket] {
        var buckets: [String: DayLocationBucket] = [:]
        for (day, id) in zip(days, ids) {
            guard let payload = records[id]?["payload"] as? Data,
                  let bucket = try? LocationPayloadCipher.decrypt(payload, using: config),
                  bucket.dayKeyUTC == day, bucket.role == role else { continue }
            buckets[day] = bucket
        }
        return buckets
    }

    private static func hasSameContent(_ previous: DayLocationBucket?, as local: DayLocationBucket) throws -> Bool {
        guard let previous else { return false }
        if previous == local { return true }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try previous == decoder.decode(DayLocationBucket.self, from: encoder.encode(local))
    }

    func purgeOwnRecords(config: PairConfiguration, context: PairSpaceContext?, pairSpace: CloudKitPairSpace) async -> Bool {
        guard config.sharedSecret.count == 32, config.keyEpoch >= 1 else { return false }
        do {
            guard try await container.accountStatus() == .available else { return false }
            let days = LocationDayKey.recentUTCDayKeys(endingAt: .now, days: LocationTimelineStore.retentionDays)
            let zones = try await pairSpace.resolvePurgeZones(for: config, cachedContext: context)
            for (scope, zoneID) in zones {
                let ids = days.map { Self.recordID(for: config, role: config.localRole, day: $0, zoneID: zoneID) }
                try await CloudKitPairSpace.deleteRecords(ids, in: pairSpace.database(for: scope))
            }
            let publicIDs = days.map { Self.recordID(for: config, role: config.localRole, day: $0, zoneID: .default) }
            try await CloudKitPairSpace.deleteRecords(publicIDs, in: container.publicCloudDatabase)
            await Self.clearLocalSyncState(for: config)
            return true
        } catch {
            return false
        }
    }

    private static func recordID(
        for config: PairConfiguration, role: PeerRole, day: String, zoneID: CKRecordZone.ID
    ) -> CKRecord.ID {
        CKRecord.ID(
            recordName: LocationPayloadCipher.dayRecordName(for: config, role: role, utcDayKey: day),
            zoneID: zoneID
        )
    }
}
