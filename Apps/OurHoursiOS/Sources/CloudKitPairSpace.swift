import CloudKit
import Foundation
import ImageIO
import UniformTypeIdentifiers
import os
import OSLog
import OurHoursCore

enum PairSpaceDatabaseScope: Sendable, Equatable {
    case privateDB
    case sharedDB
}

struct PairSpaceContext: Sendable, Equatable {
    let scope: PairSpaceDatabaseScope
    let zoneID: CKRecordZone.ID
    let shareURL: String?
    let isSameAppleIDFallback: Bool
    let needsMaintenance: Bool

    init(
        scope: PairSpaceDatabaseScope, zoneID: CKRecordZone.ID, shareURL: String?,
        isSameAppleIDFallback: Bool, needsMaintenance: Bool = false
    ) {
        self.scope = scope
        self.zoneID = zoneID
        self.shareURL = shareURL
        self.isSameAppleIDFallback = isSameAppleIDFallback
        self.needsMaintenance = needsMaintenance
    }
}

enum PairSpaceStatus: Sendable, Equatable {
    case idle
    case settingUp
    case connected(scope: PairSpaceDatabaseScope, shareURL: String?, sameAppleID: Bool)
    case unavailable(String)
    case failed(String)
}

struct PairSpaceResolutionResult: Sendable {
    let status: PairSpaceStatus
    let context: PairSpaceContext?
    let discoveredShareURL: String?
}

struct PairZoneChangeSummary: Sendable {
    let hasJournalChanges: Bool
    let changedLocationRecordNames: Set<String>
    let hasAssetChanges: Bool
    let serverChangeToken: CKServerChangeToken?
    let tokenExpired: Bool
}

enum CloudKitPairSpaceError: LocalizedError {
    case missingResult
    case unexpectedShare
    case missingAsset

    var errorDescription: String? {
        switch self {
        case .missingResult: OHText("CloudKit の処理結果を取得できませんでした", "無法取得 CloudKit 的處理結果")
        case .unexpectedShare: OHText("このペアに対応する共有スペースを確認できませんでした", "找不到這組配對的共享空間")
        case .missingAsset: OHText("共有スペースのファイルを読み込めませんでした", "無法讀取共享空間中的檔案")
        }
    }
}

actor CloudKitPairSpace {
    private struct CacheKey: Hashable {
        let pairID: UUID
        let keyEpoch: UInt32
        let role: PeerRole

        init(_ config: PairConfiguration) {
            pairID = config.pairID
            keyEpoch = config.keyEpoch
            role = config.localRole
        }
    }

    private struct CacheEntry {
        var config: PairConfiguration
        var context: PairSpaceContext
        var result: PairSpaceResolutionResult
        var bootstrapPublished: Bool
        var subscriptionVerified: Bool
    }

    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "io.github.inazumimakoto.OurHours",
        category: "PairSpace"
    )
    private static let signInMessage = OHText("iCloud にサインインすると共有スペースを利用できます", "登入 iCloud 即可使用共享空間")
    private var cache: [CacheKey: CacheEntry] = [:]
    private var cacheGeneration = 0

    private var container: CKContainer { CKContainer(identifier: CloudKitLocationSync.containerIdentifier) }

    nonisolated func database(for scope: PairSpaceDatabaseScope) -> CKDatabase {
        let container = CKContainer(identifier: CloudKitLocationSync.containerIdentifier)
        switch scope {
        case .privateDB: return container.privateCloudDatabase
        case .sharedDB: return container.sharedCloudDatabase
        }
    }

    func invalidate() {
        cache.removeAll()
        cacheGeneration += 1
    }

    func resolveContext(for config: PairConfiguration) async -> PairSpaceResolutionResult {
        guard config.sharedSecret.count == 32, config.keyEpoch >= 1 else {
            return Self.unresolved(.failed(OHText("ペア設定が不正です", "配對設定無效")))
        }

        let key = CacheKey(config)
        let generation = cacheGeneration
        do {
            guard try await container.accountStatus() == .available else {
                return Self.unresolved(.unavailable(Self.signInMessage))
            }
            try Task.checkCancellation()
            if var entry = cache[key], entry.config.matchesCredentials(of: config) {
                guard entry.context.needsMaintenance else { return entry.result }
                entry.config = config
                if config.localRole == .partnerA, entry.context.shareURL == nil {
                    do {
                        entry.context = try await resolveOwnerContext(config: config, zoneName: entry.context.zoneID.zoneName)
                    } catch {
                        Self.logger.debug("CloudKit share refresh failed: \(error as NSError, privacy: .private)")
                    }
                }
                return await maintain(entry, generation: generation)
            }

            let zoneName = PairSpaceCrypto.zoneName(for: config)
            let context: PairSpaceContext
            if config.localRole == .partnerA {
                context = try await resolveOwnerContext(config: config, zoneName: zoneName)
            } else if let participantContext = try await resolveParticipantContext(config: config, zoneName: zoneName) {
                context = participantContext
            } else {
                return Self.unresolved(.unavailable(OHText("パートナーの共有準備を待っています", "正在等另一半完成共享設定")))
            }
            try Task.checkCancellation()
            return await connect(context, config: config, generation: generation)
        } catch let error as CKError where error.code == .notAuthenticated {
            return Self.unresolved(.unavailable(Self.signInMessage))
        } catch {
            return Self.unresolved(.failed(error.localizedDescription))
        }
    }

    func acceptExternalShareMetadata(
        _ metadata: CKShare.Metadata,
        expectedConfig: PairConfiguration
    ) async -> PairSpaceResolutionResult {
        let generation = cacheGeneration
        do {
            let shareURL = Self.validatedShareURL(metadata.share.url?.absoluteString)
                ?? Self.validatedShareURL(expectedConfig.cloudShareURL)
            let context = try await acceptShare(metadata, expectedConfig: expectedConfig, shareURL: shareURL)
            return await connect(context, config: expectedConfig, generation: generation)
        } catch {
            return Self.unresolved(.failed(error.localizedDescription))
        }
    }

    private func resolveOwnerContext(config: PairConfiguration, zoneName: String) async throws -> PairSpaceContext {
        let database = database(for: .privateDB)
        let zoneID = try await ensurePrivateZone(named: zoneName)
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        let share: CKShare
        if let existing = try await Self.record(in: database, withID: shareID) {
            guard let existingShare = existing as? CKShare else {
                throw CloudKitPairSpaceError.unexpectedShare
            }
            share = existingShare
        } else {
            share = CKShare(recordZoneID: zoneID)
            share[CKShare.SystemFieldKey.title] = OHText("OurHours ふたりの記録", "OurHours 兩人的紀錄") as CKRecordValue
        }

        let savedShare: CKShare
        let canEnablePublicAccess = share.publicPermission != .readWrite
            && !share.participants.contains(where: { $0.role != .owner })
        if share.url == nil || canEnablePublicAccess {
            share.publicPermission = .readWrite
            guard let saved = try await database.save(share) as? CKShare else {
                throw CloudKitPairSpaceError.unexpectedShare
            }
            savedShare = saved
        } else {
            savedShare = share
        }

        let shareURL = Self.validatedShareURL(savedShare.url?.absoluteString)
        return PairSpaceContext(scope: .privateDB, zoneID: zoneID, shareURL: shareURL, isSameAppleIDFallback: false)
    }

    private func resolveParticipantContext(config: PairConfiguration, zoneName: String) async throws -> PairSpaceContext? {
        var resolutionError: Error?
        let embeddedURL = Self.validatedShareURL(config.cloudShareURL)
        do {
            if let zoneID = try await findZone(named: zoneName, in: .sharedDB) {
                return PairSpaceContext(
                    scope: .sharedDB, zoneID: zoneID, shareURL: embeddedURL, isSameAppleIDFallback: false
                )
            }
        } catch {
            resolutionError = error
        }

        if let embeddedURL, let url = URL(string: embeddedURL) {
            do {
                let metadata = try await container.shareMetadata(for: url)
                return try await acceptShare(metadata, expectedConfig: config, shareURL: embeddedURL)
            } catch {
                resolutionError = error
            }
        }

        do {
            if let bootstrap = try await fetchBootstrap(config: config),
               bootstrap.shareURL != embeddedURL, let url = URL(string: bootstrap.shareURL) {
                let metadata = try await container.shareMetadata(for: url)
                return try await acceptShare(metadata, expectedConfig: config, shareURL: bootstrap.shareURL)
            }
        } catch {
            resolutionError = error
        }

        if let zoneID = try await findZone(named: zoneName, in: .privateDB) {
            return PairSpaceContext(scope: .privateDB, zoneID: zoneID, shareURL: nil, isSameAppleIDFallback: true)
        }
        if let resolutionError { throw resolutionError }
        return nil
    }

    private func acceptShare(
        _ metadata: CKShare.Metadata,
        expectedConfig: PairConfiguration,
        shareURL: String?
    ) async throws -> PairSpaceContext {
        let shareID = metadata.share.recordID
        let zoneName = shareID.zoneID.zoneName
        guard expectedConfig.sharedSecret.count == 32, expectedConfig.keyEpoch >= 1,
              metadata.containerIdentifier == CloudKitLocationSync.containerIdentifier,
              shareID.recordName == CKRecordNameZoneWideShare,
              zoneName == PairSpaceCrypto.zoneName(for: expectedConfig) else {
            throw CloudKitPairSpaceError.unexpectedShare
        }

        if metadata.participantRole == .owner {
            let zoneID: CKRecordZone.ID
            if let existing = try await findZone(named: zoneName, ownerName: shareID.zoneID.ownerName, in: .privateDB) {
                zoneID = existing
            } else {
                zoneID = try await ensurePrivateZone(named: zoneName)
            }
            return PairSpaceContext(
                scope: .privateDB, zoneID: zoneID, shareURL: shareURL,
                isSameAppleIDFallback: expectedConfig.localRole != .partnerA
            )
        }

        if metadata.participantStatus != .accepted {
            _ = try await container.accept(metadata)
        }
        let zoneID = try await findZone(named: zoneName, ownerName: shareID.zoneID.ownerName, in: .sharedDB)
            ?? shareID.zoneID
        return PairSpaceContext(scope: .sharedDB, zoneID: zoneID, shareURL: shareURL, isSameAppleIDFallback: false)
    }

    private func ensurePrivateZone(named zoneName: String) async throws -> CKRecordZone.ID {
        let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
        let results = try await database(for: .privateDB).modifyRecordZones(
            saving: [CKRecordZone(zoneID: zoneID)], deleting: []
        )
        guard let saved = results.saveResults[zoneID] else { throw CloudKitPairSpaceError.missingResult }
        return try saved.get().zoneID
    }

    private func findZone(
        named zoneName: String, ownerName: String? = nil, in scope: PairSpaceDatabaseScope
    ) async throws -> CKRecordZone.ID? {
        let zones = try await database(for: scope).allRecordZones()
        if let ownerName, let exact = zones.first(where: {
            $0.zoneID.zoneName == zoneName && $0.zoneID.ownerName == ownerName
        }) {
            return exact.zoneID
        }
        return zones.first { $0.zoneID.zoneName == zoneName }?.zoneID
    }

    private func ensureSubscription(for scope: PairSpaceDatabaseScope) async -> Bool {
        let database = database(for: scope)
        let scopeName = scope == .privateDB ? "private" : "shared"
        let id = PairSpaceCrypto.subscriptionID(forScope: scopeName)
        let subscription = CKDatabaseSubscription(subscriptionID: id)
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        subscription.notificationInfo = info

        do {
            let results = try await database.modifySubscriptions(saving: [subscription], deleting: [])
            guard let saved = results.saveResults[id] else { throw CloudKitPairSpaceError.missingResult }
            _ = try saved.get()
            return true
        } catch {
            if let ckError = error as? CKError, ckError.code == .serverRejectedRequest,
               let existing = try? await database.subscription(for: id),
               existing is CKDatabaseSubscription,
               existing.notificationInfo?.shouldSendContentAvailable == true {
                return true
            }
            Self.logger.debug("CloudKit subscription verification failed: \(error as NSError, privacy: .private)")
            return false
        }
    }

    private func publishBootstrap(config: PairConfiguration, shareURL: String, zoneName: String) async -> Bool {
        do {
            let database = container.publicCloudDatabase
            let recordID = CKRecord.ID(recordName: PairSpaceCrypto.bootstrapRecordName(for: config))
            let existing = try await Self.record(in: database, withID: recordID)
            if let data = existing?["payload"] as? Data,
               let payload = try? PairSpaceCrypto.decryptBootstrap(data, using: config),
               payload.shareURL == shareURL, payload.zoneName == zoneName {
                return true
            }

            let payload = PairSpaceBootstrapPayload(
                pairID: config.pairID, keyEpoch: config.keyEpoch, shareURL: shareURL, zoneName: zoneName
            )
            let record = existing ?? CKRecord(recordType: "PairSpaceBootstrap", recordID: recordID)
            record["payload"] = try PairSpaceCrypto.encryptBootstrap(payload, using: config) as CKRecordValue
            record["updatedAt"] = payload.updatedAt as CKRecordValue
            record["schemaVersion"] = NSNumber(value: payload.schemaVersion)
            try await Self.saveRecords([record], in: database)
            return true
        } catch {
            Self.logger.debug("CloudKit bootstrap upload failed: \(error as NSError, privacy: .private)")
            return false
        }
    }

    private func fetchBootstrap(config: PairConfiguration) async throws -> PairSpaceBootstrapPayload? {
        let recordID = CKRecord.ID(recordName: PairSpaceCrypto.bootstrapRecordName(for: config))
        guard let record = try await Self.record(in: container.publicCloudDatabase, withID: recordID),
              let payload = record["payload"] as? Data else { return nil }
        let bootstrap = try PairSpaceCrypto.decryptBootstrap(payload, using: config)
        guard bootstrap.zoneName == PairSpaceCrypto.zoneName(for: config),
              Self.validatedShareURL(bootstrap.shareURL) != nil else {
            throw CloudKitPairSpaceError.unexpectedShare
        }
        return bootstrap
    }

    private func connect(
        _ context: PairSpaceContext, config: PairConfiguration, generation: Int
    ) async -> PairSpaceResolutionResult {
        await maintain(
            CacheEntry(
                config: config, context: context, result: Self.connected(context),
                bootstrapPublished: false, subscriptionVerified: false
            ),
            generation: generation
        )
    }

    private func maintain(_ cachedEntry: CacheEntry, generation: Int) async -> PairSpaceResolutionResult {
        var entry = cachedEntry
        let config = entry.config
        let context = entry.context
        let needsBootstrap = config.localRole == .partnerA
        if needsBootstrap, !entry.bootstrapPublished, let shareURL = context.shareURL {
            entry.bootstrapPublished = await publishBootstrap(
                config: config, shareURL: shareURL, zoneName: context.zoneID.zoneName
            )
        }
        if !entry.subscriptionVerified {
            entry.subscriptionVerified = await ensureSubscription(for: context.scope)
        }
        entry.context = PairSpaceContext(
            scope: context.scope, zoneID: context.zoneID, shareURL: context.shareURL,
            isSameAppleIDFallback: context.isSameAppleIDFallback,
            needsMaintenance: (needsBootstrap && !entry.bootstrapPublished) || !entry.subscriptionVerified
        )
        entry.result = Self.connected(entry.context)
        guard generation == cacheGeneration else { return Self.unresolved(.settingUp) }
        cache[CacheKey(config)] = entry
        return entry.result
    }

    private static func connected(_ context: PairSpaceContext) -> PairSpaceResolutionResult {
        PairSpaceResolutionResult(
            status: .connected(
                scope: context.scope, shareURL: context.shareURL, sameAppleID: context.isSameAppleIDFallback
            ),
            context: context,
            discoveredShareURL: context.shareURL
        )
    }

    private static func unresolved(_ status: PairSpaceStatus) -> PairSpaceResolutionResult {
        PairSpaceResolutionResult(status: status, context: nil, discoveredShareURL: nil)
    }

    private static func validatedShareURL(_ raw: String?) -> String? {
        guard let raw, PairSpaceCrypto.isValidCloudKitShareURL(raw) else { return nil }
        return raw
    }

    static func record(in database: CKDatabase, withID id: CKRecord.ID) async throws -> CKRecord? {
        let records = try await database.records(for: [id])
        return try record(from: records[id])
    }

    func fetchZoneChanges(
        in context: PairSpaceContext, since token: CKServerChangeToken?
    ) async throws -> PairZoneChangeSummary {
        let db = database(for: context.scope)
        var currentToken = token
        var hasJournalChanges = false
        var changedLocationRecordNames: Set<String> = []
        var hasAssetChanges = false
        var moreComing: Bool
        do {
            repeat {
                try Task.checkCancellation()
                let page = try await db.recordZoneChanges(inZoneWith: context.zoneID, since: currentToken, desiredKeys: [])
                try Task.checkCancellation()
                for result in page.modificationResultsByID.values {
                    // A failed result cannot be classified safely. Keep the old checkpoint.
                    let record = try result.get().record
                    switch record.recordType {
                    case "PairSharedJournal": hasJournalChanges = true
                    case "PairDayPresence": changedLocationRecordNames.insert(record.recordID.recordName)
                    case "PairEncryptedAsset": hasAssetChanges = true
                    default: break
                    }
                }
                for deletion in page.deletions {
                    switch deletion.recordType {
                    case "PairSharedJournal": hasJournalChanges = true
                    case "PairEncryptedAsset": hasAssetChanges = true
                    default: changedLocationRecordNames.insert(deletion.recordID.recordName)
                    }
                }
                currentToken = page.changeToken
                moreComing = page.moreComing
            } while moreComing
        } catch where Self.isChangeTokenExpired(error) {
            return PairZoneChangeSummary(
                hasJournalChanges: false, changedLocationRecordNames: [], hasAssetChanges: false,
                serverChangeToken: nil, tokenExpired: true
            )
        }
        return PairZoneChangeSummary(
            hasJournalChanges: hasJournalChanges, changedLocationRecordNames: changedLocationRecordNames,
            hasAssetChanges: hasAssetChanges, serverChangeToken: currentToken, tokenExpired: false
        )
    }

    private static func isChangeTokenExpired(_ error: any Error) -> Bool {
        guard let error = error as? CKError else { return false }
        switch error.code {
        case .changeTokenExpired: return true
        case .partialFailure: return error.partialErrorsByItemID?.values.contains(where: isChangeTokenExpired) == true
        default: return false
        }
    }

    private static func zoneChangeTokenPrefix(for config: PairConfiguration) -> String {
        "ourhours.zoneChangeToken.\(config.pairID.uuidString).e\(config.keyEpoch)."
    }

    private static func zoneChangeTokenKey(for config: PairConfiguration, context: PairSpaceContext) -> String {
        let scope = context.scope == .privateDB ? "private" : "shared"
        return zoneChangeTokenPrefix(for: config) + "\(scope).\(context.zoneID.zoneName).\(context.zoneID.ownerName)"
    }

    @MainActor
    static func loadZoneChangeToken(for config: PairConfiguration, context: PairSpaceContext) -> CKServerChangeToken? {
        let key = zoneChangeTokenKey(for: config, context: context)
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
    }

    @MainActor
    static func saveZoneChangeToken(_ token: CKServerChangeToken?, for config: PairConfiguration, context: PairSpaceContext) {
        guard let token, let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) else {
            return
        }
        UserDefaults.standard.set(data, forKey: zoneChangeTokenKey(for: config, context: context))
    }

    @MainActor
    static func clearZoneChangeTokens(for config: PairConfiguration) {
        let defaults = UserDefaults.standard
        let prefix = zoneChangeTokenPrefix(for: config)
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            defaults.removeObject(forKey: key)
        }
    }

    static func record(from result: Result<CKRecord, any Error>?) throws -> CKRecord? {
        guard let result else { throw CloudKitPairSpaceError.missingResult }
        do {
            return try result.get()
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    static func saveRecords(
        _ records: [CKRecord],
        savePolicy: CKModifyRecordsOperation.RecordSavePolicy = .ifServerRecordUnchanged,
        in database: CKDatabase
    ) async throws {
        guard !records.isEmpty else { return }
        let results = try await database.modifyRecords(
            saving: records, deleting: [], savePolicy: savePolicy, atomically: false
        )
        var failure: Error?
        for record in records {
            guard let result = results.saveResults[record.recordID] else { throw CloudKitPairSpaceError.missingResult }
            if case let .failure(error) = result {
                if isZoneOrAuthInvalidation(error) { throw error }
                if failure == nil || isServerRecordChanged(error) {
                    failure = error
                }
            }
        }
        if let failure { throw failure }
    }

    static func deleteRecords(_ ids: [CKRecord.ID], in database: CKDatabase) async throws {
        guard !ids.isEmpty else { return }
        let results: (saveResults: [CKRecord.ID: Result<CKRecord, any Error>], deleteResults: [CKRecord.ID: Result<Void, any Error>])
        do {
            results = try await database.modifyRecords(saving: [], deleting: ids, atomically: false)
        } catch where isAlreadyDeleted(error) {
            return
        }
        for id in ids {
            guard let result = results.deleteResults[id] else { throw CloudKitPairSpaceError.missingResult }
            if case let .failure(error) = result, !isAlreadyDeleted(error) { throw error }
        }
    }

    private static func isAlreadyDeleted(_ error: Error) -> Bool {
        guard let error = error as? CKError else { return false }
        switch error.code {
        case .unknownItem, .zoneNotFound, .userDeletedZone:
            return true
        case .partialFailure:
            guard let errors = error.partialErrorsByItemID?.values, !errors.isEmpty else { return false }
            return errors.allSatisfy(isAlreadyDeleted)
        default:
            return false
        }
    }

    static func isZoneOrAuthInvalidation(_ error: Error) -> Bool {
        guard let error = error as? CKError else { return false }
        switch error.code {
        case .zoneNotFound, .userDeletedZone, .permissionFailure, .notAuthenticated:
            return true
        case .partialFailure:
            return error.partialErrorsByItemID?.values.contains(where: isZoneOrAuthInvalidation) == true
        default:
            return false
        }
    }

    static func isServerRecordChanged(_ error: Error) -> Bool {
        guard let error = error as? CKError else { return false }
        switch error.code {
        case .serverRecordChanged:
            return true
        case .partialFailure, .batchRequestFailed:
            return error.partialErrorsByItemID?.values.contains(where: isServerRecordChanged) == true
        default:
            return false
        }
    }

    struct AssetUpload: Sendable {
        let kind: PairAssetKind
        let id: UUID
        let file: URL
        var thumbnail: URL? = nil
        var token: String { "\(kind.rawValue):\(id.uuidString)" }
    }

    // A production container can still have the original, asset-only schema.
    // Retry only rejected records, never an acknowledged write or a network failure.
    static func rejectsPreviewField(_ error: Error) -> Bool {
        guard let error = error as? CKError else { return false }
        switch error.code {
        case .invalidArguments, .serverRejectedRequest, .constraintViolation: return true
        default: return false
        }
    }

    private struct PreparedUpload: Sendable {
        let item: AssetUpload
        let file: URL
        let preview: Data?
    }

    nonisolated static func encryptedPreview(cached: Data?, original: Data, id: UUID, config: PairConfiguration) throws -> Data? {
        let limit = 48 * 1024
        func encrypt(_ jpeg: Data) throws -> Data? {
            let bytes = try PairSpaceCrypto.encryptThumbnailData(jpeg, kind: .dayPhoto, assetID: id, using: config)
            return bytes.count <= limit ? bytes : nil
        }

        if let cached, cached.count <= limit,
           let source = CGImageSourceCreateWithData(cached as CFData, nil),
           CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
           let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Int,
           let height = properties[kCGImagePropertyPixelHeight] as? Int, max(width, height) <= 384,
           CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) != nil,
           CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
           let encrypted = try encrypt(cached) {
            return encrypted
        }
        guard let generated = PhotoMetadataProcessor.inlineThumbnail(from: original) else { return nil }
        return try encrypt(generated)
    }

    private nonisolated static func prepare(_ item: AssetUpload, file: URL, config: PairConfiguration) throws -> PreparedUpload {
        try Task.checkCancellation()
        let data = try Data(contentsOf: item.file, options: .mappedIfSafe)
        let encrypted = try PairSpaceCrypto.encryptAssetData(data, kind: item.kind, assetID: item.id, using: config)
        try Task.checkCancellation()
        try encrypted.write(to: file)
        var preview: Data?
        if item.kind == .dayPhoto {
            let existing = item.thumbnail.flatMap { try? Data(contentsOf: $0) }
            preview = try encryptedPreview(cached: existing, original: data, id: item.id, config: config)
        }
        return PreparedUpload(item: item, file: file, preview: preview)
    }

    func saveEncryptedAssetsBatch(
        _ batch: [AssetUpload], config: PairConfiguration, context: PairSpaceContext,
        interactive: Bool,
        onVideoProgress: @escaping @Sendable (Double) -> Void,
        didSave: @escaping @Sendable (String) -> Void
    ) async throws {
        let files = batch.map { _ in URL.temporaryDirectory.appendingPathComponent("oha-\(UUID()).bin") }
        defer { for file in files { try? FileManager.default.removeItem(at: file) } }
        let prepared = try await withThrowingTaskGroup(of: PreparedUpload.self) { group in
            var result: [PreparedUpload] = []
            for (index, item) in batch.enumerated() {
                if index >= 2, let ready = try await group.next() { result.append(ready) }
                let file = files[index]
                group.addTask(priority: interactive ? .userInitiated : .utility) {
                    try Self.prepare(item, file: file, config: config)
                }
            }
            for try await ready in group { result.append(ready) }
            return result
        }
        try await sendPrepared(prepared, config: config, context: context, interactive: interactive,
                               includePreview: true, onVideoProgress: onVideoProgress, didSave: didSave)
    }

    private func sendPrepared(_ prepared: [PreparedUpload], config: PairConfiguration, context: PairSpaceContext,
                              interactive: Bool, includePreview: Bool,
                              onVideoProgress: @escaping @Sendable (Double) -> Void,
                              didSave: @escaping @Sendable (String) -> Void) async throws {
        var records: [CKRecord] = []
        var tokens: [CKRecord.ID: String] = [:]
        for entry in prepared {
            try Task.checkCancellation()
            let item = entry.item
            let id = try assetRecordID(item.kind, item.id, config: config, context: context)
            let record = CKRecord(recordType: "PairEncryptedAsset", recordID: id)
            record["asset"] = CKAsset(fileURL: entry.file)
            if includePreview, let preview = entry.preview { record["thumbnail"] = preview as CKRecordValue }
            record["kind"] = item.kind.rawValue as CKRecordValue
            record["updatedAt"] = Date.now as CKRecordValue
            record["schemaVersion"] = NSNumber(value: 1)
            records.append(record)
            tokens[id] = item.token
        }
        let operation = CKModifyRecordsOperation(recordsToSave: records)
        operation.savePolicy = .allKeys
        operation.isAtomic = false
        operation.qualityOfService = interactive ? .userInitiated : .utility
        if prepared.count == 1, prepared.first?.item.kind == .dayVideo {
            operation.perRecordProgressBlock = { @Sendable _, fraction in onVideoProgress(min(1, max(0, fraction))) }
        }
        operation.perRecordSaveBlock = { @Sendable [tokens] id, result in
            if case .success = result, let token = tokens[id] { didSave(token) }
        }
        let db = database(for: context.scope)
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    operation.modifyRecordsResultBlock = { @Sendable result in continuation.resume(with: result) }
                    db.add(operation)
                }
            } onCancel: { operation.cancel() }
        } catch {
            guard includePreview, !Task.isCancelled else { throw error }
            let partial = (error as? CKError)?.partialErrorsByItemID
            let rejected = Set(records.compactMap { record -> String? in
                guard record["thumbnail"] != nil,
                      Self.rejectsPreviewField(partial?[record.recordID] ?? error) else { return nil }
                return tokens[record.recordID]
            })
            guard !rejected.isEmpty else { throw error }
            try await sendPrepared(prepared.filter { rejected.contains($0.item.token) },
                config: config, context: context, interactive: interactive, includePreview: false,
                onVideoProgress: onVideoProgress, didSave: didSave)
            if let partial, partial.count > rejected.count { throw error }
        }
    }

    enum FetchedAssetResult: Sendable {
        case data(UUID, Data)
        case legacyMissingThumbnail(UUID)
        case decryptionFailed(UUID)
        case transientFailure(UUID)
    }

    // Classify every record outcome so callers can distinguish legacy records, decryption errors, and transient failures.
    func fetchAssets(
        _ ids: [UUID], kind: PairAssetKind, thumbnails: Bool, urgent: Bool,
        config: PairConfiguration, context: PairSpaceContext
    ) throws -> AsyncStream<FetchedAssetResult> {
        let lookup = try Dictionary(uniqueKeysWithValues: ids.map {
            (try assetRecordID(kind, $0, config: config, context: context), $0)
        })
        let db = database(for: context.scope)
        return AsyncStream { stream in
            let operation = CKFetchRecordsOperation(recordIDs: Array(lookup.keys))
            operation.desiredKeys = thumbnails ? ["thumbnail"] : ["asset"]
            operation.qualityOfService = urgent ? .userInitiated : .utility
            operation.perRecordResultBlock = { recordID, result in
                guard let id = lookup[recordID] else { return }
                switch result {
                case .failure(let error):
                    if thumbnails && Self.rejectsPreviewField(error) {
                        stream.yield(.legacyMissingThumbnail(id))
                    } else if !Self.isAlreadyDeleted(error) {
                        stream.yield(.transientFailure(id))
                    }
                    return
                case .success(let record):
                    do {
                        if thumbnails {
                            guard record["thumbnail"] != nil else {
                                stream.yield(.legacyMissingThumbnail(id))
                                return
                            }
                            guard let bytes = record["thumbnail"] as? Data else {
                                stream.yield(.decryptionFailed(id))
                                return
                            }
                            let jpeg = try PairSpaceCrypto.decryptThumbnailData(bytes, kind: kind, assetID: id, using: config)
                            stream.yield(.data(id, jpeg))
                        } else if let url = (record["asset"] as? CKAsset)?.fileURL {
                            let data = try PairSpaceCrypto.decryptAssetData(Data(contentsOf: url), kind: kind, assetID: id, using: config)
                            stream.yield(.data(id, data))
                        } else {
                            stream.yield(.transientFailure(id))
                        }
                    } catch {
                        // Never persist unauthenticated bytes; signal decryption failure so caller can fall back safely.
                        stream.yield(.decryptionFailed(id))
                    }
                }
            }
            operation.fetchRecordsResultBlock = { result in
                if thumbnails, case .failure(let error) = result, Self.rejectsPreviewField(error) {
                    for id in ids { stream.yield(.legacyMissingThumbnail(id)) }
                }
                stream.finish()
            }
            stream.onTermination = { reason in
                if case .cancelled = reason { operation.cancel() }
            }
            db.add(operation)
        }
    }

    func deleteEncryptedAsset(
        kind: PairAssetKind, assetID: UUID, config: PairConfiguration, context: PairSpaceContext
    ) async throws {
        let id = try assetRecordID(kind, assetID, config: config, context: context)
        do {
            _ = try await database(for: context.scope).deleteRecord(withID: id)
        } catch let error as CKError where error.code == .unknownItem {
            return
        }
    }

    private func assetRecordID(
        _ kind: PairAssetKind, _ assetID: UUID, config: PairConfiguration, context: PairSpaceContext
    ) throws -> CKRecord.ID {
        guard config.sharedSecret.count == 32, config.keyEpoch >= 1 else {
            throw PairSpaceCryptoError.invalidConfiguration
        }
        guard context.zoneID.zoneName == PairSpaceCrypto.zoneName(for: config) else {
            throw CloudKitPairSpaceError.unexpectedShare
        }
        return CKRecord.ID(
            recordName: PairSpaceCrypto.assetRecordName(for: config, kind: kind, assetID: assetID), zoneID: context.zoneID
        )
    }

    func resolvePurgeZones(
        for config: PairConfiguration, cachedContext: PairSpaceContext?
    ) async throws -> [(PairSpaceDatabaseScope, CKRecordZone.ID)] {
        if let cachedContext { return [(cachedContext.scope, cachedContext.zoneID)] }
        guard try await container.accountStatus() == .available else {
            throw CloudKitPairSpaceError.missingResult
        }
        let zoneName = PairSpaceCrypto.zoneName(for: config)
        var zones: [(PairSpaceDatabaseScope, CKRecordZone.ID)] = []
        for scope: PairSpaceDatabaseScope in [.sharedDB, .privateDB] {
            do {
                if let zoneID = try await findZone(named: zoneName, in: scope) {
                    zones.append((scope, zoneID))
                }
            } catch where Self.isAlreadyDeleted(error) {
                continue
            }
        }
        return zones
    }

    func purgePairSpace(config: PairConfiguration) async -> Bool {
        cache = cache.filter { $0.key.pairID != config.pairID }
        cacheGeneration += 1
        await Self.clearZoneChangeTokens(for: config)
        do {
            guard try await container.accountStatus() == .available else { return false }
            let zoneName = PairSpaceCrypto.zoneName(for: config)
            if config.localRole == .partnerA {
                let zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
                do {
                    _ = try await database(for: .privateDB).deleteRecordZone(withID: zoneID)
                } catch where Self.isAlreadyDeleted(error) {
                    // An earlier attempt may have deleted the zone before removing the bootstrap.
                }
                let bootstrapID = CKRecord.ID(recordName: PairSpaceCrypto.bootstrapRecordName(for: config))
                try await Self.deleteRecords([bootstrapID], in: container.publicCloudDatabase)
            } else {
                let zoneID: CKRecordZone.ID?
                do {
                    zoneID = try await findZone(named: zoneName, in: .sharedDB)
                } catch where Self.isAlreadyDeleted(error) {
                    return true
                }
                if let zoneID {
                    let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
                    try await Self.deleteRecords([shareID], in: database(for: .sharedDB))
                }
            }
            return true
        } catch {
            Self.logger.debug("CloudKit pair space purge failed: \(error as NSError, privacy: .private)")
            return false
        }
    }
}
