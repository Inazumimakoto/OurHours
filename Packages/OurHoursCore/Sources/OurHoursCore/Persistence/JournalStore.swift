import Foundation
import Synchronization

public enum JournalStoreError: Error, Sendable, Equatable {
    case invalidTimeRange
    case recordNotFound
}

public final class JournalStore: Sendable {
    // Serialize read-modify-write operations even when stores share a directory.
    private static let lock = Mutex(())
    public let directory: URL
    private var journalURL: URL { directory.appendingPathComponent("journal.json") }
    private static var atomicWriteOptions: Data.WritingOptions {
        #if os(iOS)
        return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        return .atomic
        #endif
    }

    public init(directory: URL = URL.applicationSupportDirectory.appendingPathComponent("OurHours")) {
        self.directory = directory
    }

    public func load() throws -> JournalSnapshot {
        try Self.lock.withLock { _ in try read() }
    }

    @discardableResult
    public func setSharedCycle(
        role: PeerRole, pairID: UUID, profile: CycleProfileData?, after remoteTimestamp: Date = .distantPast,
        consentUpdatedAt: Date? = nil
    ) throws -> JournalSnapshot {
        try modify { snapshot in
            let previous = snapshot.roleCycles[role.shortCode]
            snapshot.roleCycles[role.shortCode] = SyncedCycleData(
                pairID: pairID, profile: profile,
                updatedAt: Self.monotonicNow(after: previous?.updatedAt ?? .distantPast, remoteTimestamp),
                consentUpdatedAt: consentUpdatedAt == .distantPast ? previous?.decisionDate ?? .distantPast : consentUpdatedAt
            )
        }
    }

    /// Install an observed author version, or evict a display cache without inventing a version.
    @discardableResult
    public func replaceCycleSlot(for role: PeerRole, with slot: SyncedCycleData?) throws -> JournalSnapshot {
        try modify { $0.roleCycles[role.shortCode] = slot }
    }

    @discardableResult
    public func setRoleProfile(
        role: PeerRole,
        bubbleColor: BubbleColorTheme,
        birthday: CalendarDateValue?,
        avatarAssetID: UUID? = nil,
        expression: BubbleExpression = .classic,
        expressionRotationPool: [BubbleExpression] = [],
        decorations: BubbleDecorationLoadout = .none,
        plusEntitlement: SyncedPlusEntitlement? = nil
    ) throws -> JournalSnapshot {
        try modify { snapshot in
            let existing = snapshot.roleProfiles[role.shortCode]
            let ts = Self.monotonicNow(after: existing?.updatedAt ?? .distantPast)
            let resolvedPlus: SyncedPlusEntitlement?
            if let plusEntitlement {
                if let existingPlus = existing?.plusEntitlement,
                   plusEntitlement.hasSameGrant(as: existingPlus) {
                    // Preserve original grant timestamp across cosmetic-only profile edits.
                    resolvedPlus = existingPlus
                } else {
                    resolvedPlus = plusEntitlement
                }
            } else {
                resolvedPlus = existing?.plusEntitlement
            }
            snapshot.roleProfiles[role.shortCode] = SyncedRoleProfile(
                bubbleColor: bubbleColor,
                birthday: birthday,
                avatarAssetID: avatarAssetID,
                expression: expression,
                expressionRotationPool: expressionRotationPool,
                decorations: decorations,
                plusEntitlement: resolvedPlus,
                updatedAt: ts
            )
        }
    }

    @discardableResult
    public func revokeRolePlusEntitlement(role: PeerRole, at now: Date = Date()) throws -> JournalSnapshot {
        try modify { snapshot in
            guard let existing = snapshot.roleProfiles[role.shortCode],
                  existing.plusEntitlement?.isActive != false else { return }
            let profileTS = Self.monotonicNow(after: existing.updatedAt)
            let existingGrantTS = existing.plusEntitlement?.updatedAt ?? .distantPast
            let entitlementTS = max(now, existingGrantTS.addingTimeInterval(0.001))
            snapshot.roleProfiles[role.shortCode] = SyncedRoleProfile(
                bubbleColor: existing.bubbleColor,
                birthday: existing.birthday,
                avatarAssetID: existing.avatarAssetID,
                expression: existing.expression,
                expressionRotationPool: existing.expressionRotationPool,
                decorations: existing.decorations,
                plusEntitlement: SyncedPlusEntitlement(
                    isActive: false,
                    kind: nil,
                    expiresAt: nil,
                    updatedAt: entitlementTS
                ),
                updatedAt: profileTS
            )
        }
    }

    @discardableResult
    public func clearRoleProfiles() throws -> JournalSnapshot {
        try modify {
            $0.roleProfiles = [:]
            $0.anniversary = nil
        }
    }

    @discardableResult
    public func setAnniversary(_ date: CalendarDateValue?) throws -> JournalSnapshot {
        try modify { snapshot in
            let ts = Self.monotonicNow(after: snapshot.anniversary?.updatedAt ?? .distantPast)
            snapshot.anniversary = SyncedAnniversary(date: date, updatedAt: ts)
        }
    }

    @discardableResult
    public func addManualRecord(pairID: UUID?, startedAt: Date, endedAt: Date) throws -> JournalSnapshot {
        guard endedAt > startedAt else { throw JournalStoreError.invalidTimeRange }
        return try modify { snapshot in
            let now = Date()
            snapshot.manualRecords.append(ManualEncounterRecord(
                id: UUID(), pairID: pairID, startedAt: startedAt, endedAt: endedAt,
                createdAt: now, updatedAt: now
            ))
        }
    }

    @discardableResult
    public func updateManualRecord(id: UUID, startedAt: Date, endedAt: Date) throws -> JournalSnapshot {
        guard endedAt > startedAt else { throw JournalStoreError.invalidTimeRange }
        return try modify { snapshot in
            guard let index = snapshot.manualRecords.firstIndex(where: { $0.id == id }) else {
                throw JournalStoreError.recordNotFound
            }
            let record = snapshot.manualRecords[index]
            let ts = Self.monotonicNow(after: record.updatedAt)
            snapshot.manualRecords[index] = ManualEncounterRecord(
                id: record.id, pairID: record.pairID, startedAt: startedAt, endedAt: endedAt,
                createdAt: record.createdAt, updatedAt: ts
            )
            snapshot.deletedManualRecords[id] = nil
        }
    }

    @discardableResult
    public func deleteManualRecord(id: UUID) throws -> JournalSnapshot {
        try modify { snapshot in
            guard let index = snapshot.manualRecords.firstIndex(where: { $0.id == id }) else {
                throw JournalStoreError.recordNotFound
            }
            let record = snapshot.manualRecords.remove(at: index)
            snapshot.deletedManualRecords[id] = Self.monotonicNow(
                after: record.updatedAt,
                snapshot.deletedManualRecords[id] ?? .distantPast
            )
        }
    }

    @discardableResult
    public func setSessionOverride(sessionID: UUID, action: SessionOverrideAction, pairID: UUID? = nil) throws -> JournalSnapshot {
        try setSessionOverrides([sessionID: action], pairID: pairID)
    }

    @discardableResult
    public func setSessionOverrides(_ updates: [UUID: SessionOverrideAction], pairID: UUID? = nil) throws -> JournalSnapshot {
        for action in updates.values {
            if case let .edited(startedAt, endedAt) = action, !(endedAt > startedAt) {
                throw JournalStoreError.invalidTimeRange
            }
        }
        guard !updates.isEmpty else { return try load() }
        return try modify { snapshot in
            let floors = updates.keys.map { id in
                max(snapshot.sessionOverrides[id]?.updatedAt ?? .distantPast, snapshot.deletedSessionOverrides[id] ?? .distantPast)
            }
            let ts = Self.monotonicNow(after: floors)
            for (sessionID, action) in updates {
                snapshot.deletedSessionOverrides[sessionID] = nil
                snapshot.sessionOverrides[sessionID] = SessionOverride(
                    sessionID: sessionID,
                    action: action,
                    updatedAt: ts,
                    pairID: pairID ?? snapshot.sessionOverrides[sessionID]?.pairID
                )
            }
        }
    }

    @discardableResult
    public func clearSessionOverride(sessionID: UUID) throws -> JournalSnapshot {
        try modify { snapshot in
            snapshot.deletedSessionOverrides[sessionID] = Self.monotonicNow(
                after: snapshot.sessionOverrides[sessionID]?.updatedAt ?? .distantPast,
                snapshot.deletedSessionOverrides[sessionID] ?? .distantPast
            )
            snapshot.sessionOverrides[sessionID] = nil
        }
    }

    @discardableResult
    public func setMemo(dayKey: String, text: String, pairID: UUID? = nil, authorRole: PeerRole? = nil) throws -> JournalSnapshot {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return try modify { snapshot in
            let existingMemoAt = snapshot.dailyMemos[dayKey]?.updatedAt ?? .distantPast
            let existingDeletedAt = snapshot.deletedMemoDays[dayKey] ?? .distantPast
            let ts = Self.monotonicNow(after: existingMemoAt, existingDeletedAt)
            if trimmed.isEmpty {
                snapshot.dailyMemos[dayKey] = nil
                snapshot.deletedMemoDays[dayKey] = ts
            } else {
                snapshot.dailyMemos[dayKey] = DailyMemo(
                    dayKey: dayKey, text: trimmed, updatedAt: ts,
                    pairID: pairID ?? snapshot.dailyMemos[dayKey]?.pairID,
                    authorRole: authorRole ?? snapshot.dailyMemos[dayKey]?.authorRole
                )
                snapshot.deletedMemoDays[dayKey] = nil
            }
        }
    }

    @discardableResult
    public func setRoleMemo(dayKey: String, role: PeerRole, text: String, pairID: UUID? = nil) throws -> JournalSnapshot {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = DailyMemo.roleMemoKey(dayKey: dayKey, role: role)
        return try modify { snapshot in
            let existingMemoAt = snapshot.roleDailyMemos[key]?.updatedAt ?? .distantPast
            let existingDeletedAt = snapshot.deletedRoleMemoKeys[key] ?? .distantPast
            let legacyMemo = snapshot.dailyMemos[dayKey]
            let legacyMatchesRole = legacyMemo != nil && (legacyMemo?.authorRole == nil || legacyMemo?.authorRole == role)
            let legacyAt = legacyMatchesRole ? (legacyMemo?.updatedAt ?? .distantPast) : .distantPast
            let ts = Self.monotonicNow(after: existingMemoAt, existingDeletedAt, legacyAt)
            if trimmed.isEmpty {
                snapshot.roleDailyMemos[key] = nil
                snapshot.deletedRoleMemoKeys[key] = ts
                if legacyMatchesRole {
                    snapshot.dailyMemos[dayKey] = nil
                    snapshot.deletedMemoDays[dayKey] = ts
                }
            } else {
                snapshot.roleDailyMemos[key] = DailyMemo(
                    dayKey: dayKey,
                    text: trimmed,
                    updatedAt: ts,
                    pairID: pairID ?? snapshot.roleDailyMemos[key]?.pairID,
                    authorRole: role
                )
                snapshot.deletedRoleMemoKeys[key] = nil
            }
        }
    }

    @discardableResult
    public func addDayPhoto(_ photo: DayPhotoAttachment) throws -> JournalSnapshot {
        try addDayPhotos([photo])
    }

    @discardableResult
    public func addDayPhotos(_ photos: [DayPhotoAttachment]) throws -> JournalSnapshot {
        try modify { snapshot in
            for photo in photos {
                Self.storeDayPhoto(photo, in: &snapshot)
            }
        }
    }

    public func fillMissingPhotoLocations(_ coordinates: [UUID: GeoCoordinate], name: String) throws -> JournalSnapshot {
        try modify { snapshot in
            for index in snapshot.dayPhotos.indices {
                var photo = snapshot.dayPhotos[index]
                guard photo.locationName == nil, let expected = coordinates[photo.id], expected == photo.coordinate else { continue }
                photo.locationName = name
                Self.storeDayPhoto(photo, in: &snapshot)
            }
        }
    }

    private static func storeDayPhoto(_ photo: DayPhotoAttachment, in snapshot: inout JournalSnapshot) {
        let existingIndex = snapshot.dayPhotos.firstIndex(where: { $0.id == photo.id })
        let existing = existingIndex.map { snapshot.dayPhotos[$0] }
        let existingAt = existing?.updatedAt ?? .distantPast
        let deletedAt = snapshot.deletedDayPhotos[photo.id] ?? .distantPast
        let ts = Self.monotonicNow(after: photo.updatedAt, existingAt, deletedAt)
        let normalizedName = Self.normalizedOptionalText(photo.locationName)
        let normalizedCoord = photo.coordinate?.isValid == true ? photo.coordinate : nil
        let normalizedTags = DayPhotoAttachment.normalizedTags(photo.tags)
        let (tagAddedAt, removedTags) = Self.updatedTagMetadata(
            existing: existing,
            nextTags: normalizedTags,
            timestamp: ts
        )
        let locationChanged = existing == nil
            || existing?.placeTagID != photo.placeTagID
            || existing?.coordinate != normalizedCoord
            || existing?.locationName != normalizedName
        let planChanged = existing == nil
            || existing?.planID != photo.planID
            || existing?.excludedPlanIDs != photo.excludedPlanIDs
        let stored = DayPhotoAttachment(
            id: photo.id, pairID: photo.pairID, dayKey: photo.dayKey, authorRole: photo.authorRole,
            mediaKind: photo.mediaKind, durationSeconds: photo.durationSeconds,
            linkedDayKeys: photo.linkedDayKeys,
            linkedDayKeyAddedAt: photo.linkedDayKeyAddedAt,
            removedLinkedDayKeys: photo.removedLinkedDayKeys,
            linkedPlanIDs: photo.linkedPlanIDs,
            linkedPlanAddedAt: photo.linkedPlanAddedAt,
            removedLinkedPlans: photo.removedLinkedPlans,
            linkedPlaceTagIDs: photo.linkedPlaceTagIDs,
            linkedPlaceTagAddedAt: photo.linkedPlaceTagAddedAt,
            removedLinkedPlaceTags: photo.removedLinkedPlaceTags,
            contentFingerprint: photo.contentFingerprint ?? existing?.contentFingerprint,
            thumbnailAssetID: photo.thumbnailAssetID, placeTagID: photo.placeTagID,
            coordinate: normalizedCoord,
            capturedAt: photo.capturedAt, locationName: normalizedName,
            planID: photo.planID, excludedPlanIDs: photo.excludedPlanIDs,
            tags: normalizedTags,
            locationUpdatedAt: locationChanged ? ts : existing?.effectiveLocationUpdatedAt,
            planUpdatedAt: planChanged ? ts : existing?.effectivePlanUpdatedAt,
            tagAddedAt: tagAddedAt,
            removedTags: removedTags,
            createdAt: existing?.createdAt ?? photo.createdAt,
            updatedAt: ts
        )
        if let existingIndex {
            snapshot.dayPhotos[existingIndex] = stored
        } else {
            snapshot.dayPhotos.append(stored)
        }
        snapshot.deletedDayPhotos[photo.id] = nil
    }

    @discardableResult
    public func updateDayPhotoLocation(
        id: UUID,
        coordinate: GeoCoordinate?,
        locationName: String?,
        placeTagID: UUID? = nil
    ) throws -> JournalSnapshot {
        try modify { snapshot in
            guard let index = snapshot.dayPhotos.firstIndex(where: { $0.id == id }) else {
                throw JournalStoreError.recordNotFound
            }
            let existing = snapshot.dayPhotos[index]
            let ts = Self.monotonicNow(
                after: existing.updatedAt,
                existing.effectiveLocationUpdatedAt,
                snapshot.deletedDayPhotos[id] ?? .distantPast
            )
            snapshot.dayPhotos[index] = DayPhotoAttachment(
                id: existing.id, pairID: existing.pairID, dayKey: existing.dayKey, authorRole: existing.authorRole,
                mediaKind: existing.mediaKind, durationSeconds: existing.durationSeconds,
                linkedDayKeys: existing.linkedDayKeys,
                linkedDayKeyAddedAt: existing.linkedDayKeyAddedAt,
                removedLinkedDayKeys: existing.removedLinkedDayKeys,
                linkedPlanIDs: existing.linkedPlanIDs,
                linkedPlanAddedAt: existing.linkedPlanAddedAt,
                removedLinkedPlans: existing.removedLinkedPlans,
                linkedPlaceTagIDs: existing.linkedPlaceTagIDs,
                linkedPlaceTagAddedAt: existing.linkedPlaceTagAddedAt,
                removedLinkedPlaceTags: existing.removedLinkedPlaceTags,
                contentFingerprint: existing.contentFingerprint,
                thumbnailAssetID: existing.thumbnailAssetID, placeTagID: placeTagID,
                coordinate: coordinate?.isValid == true ? coordinate : nil,
                capturedAt: existing.capturedAt, locationName: Self.normalizedOptionalText(locationName),
                planID: existing.planID, excludedPlanIDs: existing.excludedPlanIDs,
                tags: existing.tags,
                locationUpdatedAt: ts,
                planUpdatedAt: existing.effectivePlanUpdatedAt,
                tagAddedAt: existing.tagAddedAt,
                removedTags: existing.removedTags,
                createdAt: existing.createdAt, updatedAt: ts
            )
            snapshot.deletedDayPhotos[id] = nil
        }
    }

    @discardableResult
    public func setDayPhotoPlanLinked(id: UUID, planID: UUID, linked: Bool) throws -> JournalSnapshot {
        try modify { snapshot in
            guard var photo = snapshot.dayPhotos.first(where: { $0.id == id }) else {
                throw JournalStoreError.recordNotFound
            }
            photo.setPlanLinked(planID, linked: linked)
            Self.storeDayPhoto(photo, in: &snapshot)
        }
    }

    @discardableResult
    public func updateDayPhotoPlanAssignment(
        id: UUID,
        planID: UUID?,
        excludedPlanIDs: [UUID]
    ) throws -> JournalSnapshot {
        try modify { snapshot in
            guard let index = snapshot.dayPhotos.firstIndex(where: { $0.id == id }) else {
                throw JournalStoreError.recordNotFound
            }
            let existing = snapshot.dayPhotos[index]
            let ts = Self.monotonicNow(
                after: existing.updatedAt,
                existing.effectivePlanUpdatedAt,
                snapshot.deletedDayPhotos[id] ?? .distantPast
            )
            snapshot.dayPhotos[index] = DayPhotoAttachment(
                id: existing.id, pairID: existing.pairID, dayKey: existing.dayKey, authorRole: existing.authorRole,
                mediaKind: existing.mediaKind, durationSeconds: existing.durationSeconds,
                linkedDayKeys: existing.linkedDayKeys,
                linkedDayKeyAddedAt: existing.linkedDayKeyAddedAt,
                removedLinkedDayKeys: existing.removedLinkedDayKeys,
                linkedPlanIDs: existing.linkedPlanIDs,
                linkedPlanAddedAt: existing.linkedPlanAddedAt,
                removedLinkedPlans: existing.removedLinkedPlans,
                linkedPlaceTagIDs: existing.linkedPlaceTagIDs,
                linkedPlaceTagAddedAt: existing.linkedPlaceTagAddedAt,
                removedLinkedPlaceTags: existing.removedLinkedPlaceTags,
                contentFingerprint: existing.contentFingerprint,
                thumbnailAssetID: existing.thumbnailAssetID, placeTagID: existing.placeTagID,
                coordinate: existing.coordinate, capturedAt: existing.capturedAt,
                locationName: existing.locationName,
                planID: planID,
                excludedPlanIDs: excludedPlanIDs,
                tags: existing.tags,
                locationUpdatedAt: existing.effectiveLocationUpdatedAt,
                planUpdatedAt: ts,
                tagAddedAt: existing.tagAddedAt,
                removedTags: existing.removedTags,
                createdAt: existing.createdAt, updatedAt: ts
            )
            snapshot.deletedDayPhotos[id] = nil
        }
    }

    @discardableResult
    public func updateDayPhotoTags(
        id: UUID,
        tags: [String]
    ) throws -> JournalSnapshot {
        try modify { snapshot in
            guard let index = snapshot.dayPhotos.firstIndex(where: { $0.id == id }) else {
                throw JournalStoreError.recordNotFound
            }
            let existing = snapshot.dayPhotos[index]
            let normalizedTags = DayPhotoAttachment.normalizedTags(tags)
            let floorDates = [existing.updatedAt, snapshot.deletedDayPhotos[id] ?? .distantPast]
                + Array(existing.tagAddedAt.values)
                + Array(existing.removedTags.values)
            let ts = Self.monotonicNow(after: floorDates)
            let (tagAddedAt, removedTags) = Self.updatedTagMetadata(
                existing: existing,
                nextTags: normalizedTags,
                timestamp: ts
            )
            snapshot.dayPhotos[index] = DayPhotoAttachment(
                id: existing.id, pairID: existing.pairID, dayKey: existing.dayKey, authorRole: existing.authorRole,
                mediaKind: existing.mediaKind, durationSeconds: existing.durationSeconds,
                linkedDayKeys: existing.linkedDayKeys,
                linkedDayKeyAddedAt: existing.linkedDayKeyAddedAt,
                removedLinkedDayKeys: existing.removedLinkedDayKeys,
                linkedPlanIDs: existing.linkedPlanIDs,
                linkedPlanAddedAt: existing.linkedPlanAddedAt,
                removedLinkedPlans: existing.removedLinkedPlans,
                linkedPlaceTagIDs: existing.linkedPlaceTagIDs,
                linkedPlaceTagAddedAt: existing.linkedPlaceTagAddedAt,
                removedLinkedPlaceTags: existing.removedLinkedPlaceTags,
                contentFingerprint: existing.contentFingerprint,
                thumbnailAssetID: existing.thumbnailAssetID, placeTagID: existing.placeTagID,
                coordinate: existing.coordinate, capturedAt: existing.capturedAt,
                locationName: existing.locationName,
                planID: existing.planID, excludedPlanIDs: existing.excludedPlanIDs,
                tags: normalizedTags,
                locationUpdatedAt: existing.effectiveLocationUpdatedAt,
                planUpdatedAt: existing.effectivePlanUpdatedAt,
                tagAddedAt: tagAddedAt,
                removedTags: removedTags,
                createdAt: existing.createdAt, updatedAt: ts
            )
            snapshot.deletedDayPhotos[id] = nil
        }
    }

    @discardableResult
    public func deleteDayPhoto(id: UUID) throws -> JournalSnapshot {
        try modify { snapshot in
            guard let index = snapshot.dayPhotos.firstIndex(where: { $0.id == id }) else {
                throw JournalStoreError.recordNotFound
            }
            let existing = snapshot.dayPhotos.remove(at: index)
            snapshot.deletedDayPhotos[id] = Self.monotonicNow(
                after: existing.updatedAt, snapshot.deletedDayPhotos[id] ?? .distantPast
            )
            for idx in snapshot.wishItems.indices {
                let wish = snapshot.wishItems[idx]
                guard wish.linkedPhotoIDs.contains(id) else { continue }
                let floorDates = [
                    wish.updatedAt,
                    snapshot.deletedWishItems[wish.id] ?? .distantPast,
                    wish.linkedPhotoAddedAt[id] ?? .distantPast,
                    wish.removedLinkedPhotoIDs[id] ?? .distantPast
                ]
                let ts = Self.monotonicNow(after: floorDates)
                var nextAdded = wish.linkedPhotoAddedAt
                nextAdded[id] = nil
                var nextRemoved = wish.removedLinkedPhotoIDs
                nextRemoved[id] = ts
                snapshot.wishItems[idx] = PairWishItem(
                    id: wish.id,
                    pairID: wish.pairID,
                    title: wish.title,
                    category: wish.category,
                    isCompleted: wish.isCompleted,
                    completedDayKey: wish.completedDayKey,
                    linkedPhotoIDs: wish.linkedPhotoIDs.filter { $0 != id },
                    linkedPhotoAddedAt: nextAdded,
                    removedLinkedPhotoIDs: nextRemoved,
                    note: wish.note,
                    detailsUpdatedAt: wish.effectiveDetailsUpdatedAt,
                    completionUpdatedAt: wish.effectiveCompletionUpdatedAt,
                    authorRole: wish.authorRole,
                    createdAt: wish.createdAt,
                    updatedAt: ts
                )
            }
        }
    }

    @discardableResult
    public func addDayPlaceTag(_ tag: DayPlaceTag) throws -> JournalSnapshot {
        let trimmedName = tag.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try modify { snapshot in
            let existingIndex = snapshot.dayPlaceTags.firstIndex(where: { $0.id == tag.id })
            let existingAt = existingIndex.map { snapshot.dayPlaceTags[$0].updatedAt } ?? .distantPast
            let deletedAt = snapshot.deletedDayPlaceTags[tag.id] ?? .distantPast
            let ts = Self.monotonicNow(after: tag.updatedAt, existingAt, deletedAt)
            let stored = DayPlaceTag(
                id: tag.id, pairID: tag.pairID, dayKey: tag.dayKey, name: trimmedName,
                address: Self.normalizedOptionalText(tag.address),
                coordinate: tag.coordinate?.isValid == true ? tag.coordinate : nil,
                authorRole: tag.authorRole,
                createdAt: existingIndex.map { snapshot.dayPlaceTags[$0].createdAt } ?? tag.createdAt,
                updatedAt: ts
            )
            if let existingIndex {
                snapshot.dayPlaceTags[existingIndex] = stored
            } else {
                snapshot.dayPlaceTags.append(stored)
            }
            snapshot.deletedDayPlaceTags[tag.id] = nil
        }
    }

    @discardableResult
    public func deleteDayPlaceTag(id: UUID) throws -> JournalSnapshot {
        try modify { snapshot in
            guard let index = snapshot.dayPlaceTags.firstIndex(where: { $0.id == id }) else {
                throw JournalStoreError.recordNotFound
            }
            let existing = snapshot.dayPlaceTags.remove(at: index)
            snapshot.deletedDayPlaceTags[id] = Self.monotonicNow(
                after: existing.updatedAt, snapshot.deletedDayPlaceTags[id] ?? .distantPast
            )
        }
    }

    @discardableResult
    public func upsertPlanEvent(_ event: PairPlanEvent) throws -> JournalSnapshot {
        let trimmedTitle = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedMemo = Self.normalizedOptionalText(event.memo)
        let cleanedInputChecklist = event.checklist.compactMap { item -> PairPlanChecklistItem? in
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            return PairPlanChecklistItem(
                id: item.id,
                title: title,
                isDone: item.isDone,
                kind: item.kind,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt
            )
        }
        return try modify { snapshot in
            let existingIndex = snapshot.planEvents.firstIndex(where: { $0.id == event.id })
            let existing = existingIndex.map { snapshot.planEvents[$0] }
            let existingAt = existing?.updatedAt ?? .distantPast
            let deletedAt = snapshot.deletedPlanEvents[event.id] ?? .distantPast
            var floorDates: [Date] = [
                event.updatedAt,
                existingAt,
                deletedAt,
                existing?.effectiveDetailsUpdatedAt ?? .distantPast
            ]
            if let existing {
                floorDates.append(contentsOf: existing.deletedChecklistItemIDs.values)
                floorDates.append(contentsOf: existing.checklist.compactMap(\.updatedAt))
            }
            floorDates.append(contentsOf: event.deletedChecklistItemIDs.values)
            let ts = Self.monotonicNow(after: floorDates)

            let existingItemsByID = Dictionary(
                uniqueKeysWithValues: (existing?.checklist ?? []).map { ($0.id, $0) }
            )
            var nextDeletedItems = existing?.deletedChecklistItemIDs ?? [:]
            for (id, date) in event.deletedChecklistItemIDs {
                nextDeletedItems[id] = max(nextDeletedItems[id] ?? .distantPast, date)
            }

            let nextItemIDs = Set(cleanedInputChecklist.map(\.id))
            if let existing {
                for oldItem in existing.checklist where !nextItemIDs.contains(oldItem.id) {
                    nextDeletedItems[oldItem.id] = max(nextDeletedItems[oldItem.id] ?? .distantPast, ts)
                }
            }

            let eventCreatedAt = existing?.createdAt ?? event.createdAt
            let normalizedChecklist: [PairPlanChecklistItem] = cleanedInputChecklist.enumerated().map { idx, item in
                nextDeletedItems[item.id] = nil
                if let prev = existingItemsByID[item.id] {
                    let prevCreated = prev.createdAt ?? item.createdAt ?? eventCreatedAt.addingTimeInterval(Double(idx) * 0.001)
                    if prev.hasSameContent(as: item) {
                        return PairPlanChecklistItem(
                            id: item.id,
                            title: item.title,
                            isDone: item.isDone,
                            kind: item.kind,
                            createdAt: prevCreated,
                            updatedAt: prev.updatedAt ?? existing?.updatedAt ?? ts
                        )
                    } else {
                        return PairPlanChecklistItem(
                            id: item.id,
                            title: item.title,
                            isDone: item.isDone,
                            kind: item.kind,
                            createdAt: prevCreated,
                            updatedAt: ts
                        )
                    }
                } else {
                    let created = item.createdAt ?? ts.addingTimeInterval(Double(idx) * 0.0001)
                    return PairPlanChecklistItem(
                        id: item.id,
                        title: item.title,
                        isDone: item.isDone,
                        kind: item.kind,
                        createdAt: created,
                        updatedAt: ts
                    )
                }
            }

            let detailsChanged = existing == nil
                || existing?.title != trimmedTitle
                || existing?.startDayKey != event.startDayKey
                || existing?.endDayKey != event.endDayKey
                || existing?.icon != event.icon
                || existing?.memo != normalizedMemo
            let nextDetailsUpdatedAt = detailsChanged
                ? ts
                : (existing?.effectiveDetailsUpdatedAt ?? ts)

            let stored = PairPlanEvent(
                id: event.id,
                pairID: event.pairID,
                title: trimmedTitle,
                startDayKey: event.startDayKey,
                endDayKey: event.endDayKey,
                icon: event.icon,
                memo: normalizedMemo,
                checklist: normalizedChecklist,
                deletedChecklistItemIDs: nextDeletedItems,
                detailsUpdatedAt: nextDetailsUpdatedAt,
                authorRole: event.authorRole,
                createdAt: eventCreatedAt,
                updatedAt: ts
            )
            if let existingIndex {
                snapshot.planEvents[existingIndex] = stored
            } else {
                snapshot.planEvents.append(stored)
            }
            snapshot.deletedPlanEvents[event.id] = nil
        }
    }

    @discardableResult
    public func deletePlanEvent(id: UUID) throws -> JournalSnapshot {
        try modify { snapshot in
            guard let index = snapshot.planEvents.firstIndex(where: { $0.id == id }) else {
                throw JournalStoreError.recordNotFound
            }
            let existing = snapshot.planEvents.remove(at: index)
            snapshot.deletedPlanEvents[id] = Self.monotonicNow(
                after: existing.updatedAt, snapshot.deletedPlanEvents[id] ?? .distantPast
            )
            for idx in snapshot.dayPhotos.indices {
                var photo = snapshot.dayPhotos[idx]
                let needsPlanClear = photo.planID == id
                let needsExcludedClear = photo.excludedPlanIDs.contains(id)
                guard needsPlanClear || needsExcludedClear || photo.linkedPlanIDs.contains(id) else { continue }
                let ts = Self.monotonicNow(
                    after: photo.updatedAt,
                    photo.effectivePlanUpdatedAt,
                    snapshot.deletedDayPhotos[photo.id] ?? .distantPast
                )
                if photo.linkedPlanIDs.contains(id) { photo.setPlanLinked(id, linked: false, at: ts) }
                snapshot.dayPhotos[idx] = DayPhotoAttachment(
                    id: photo.id, pairID: photo.pairID, dayKey: photo.dayKey, authorRole: photo.authorRole,
                    mediaKind: photo.mediaKind, durationSeconds: photo.durationSeconds,
                    linkedDayKeys: photo.linkedDayKeys,
                    linkedDayKeyAddedAt: photo.linkedDayKeyAddedAt,
                    removedLinkedDayKeys: photo.removedLinkedDayKeys,
                    linkedPlanIDs: photo.linkedPlanIDs,
                    linkedPlanAddedAt: photo.linkedPlanAddedAt,
                    removedLinkedPlans: photo.removedLinkedPlans,
                    linkedPlaceTagIDs: photo.linkedPlaceTagIDs,
                    linkedPlaceTagAddedAt: photo.linkedPlaceTagAddedAt,
                    removedLinkedPlaceTags: photo.removedLinkedPlaceTags,
                    contentFingerprint: photo.contentFingerprint,
                    thumbnailAssetID: photo.thumbnailAssetID, placeTagID: photo.placeTagID,
                    coordinate: photo.coordinate, capturedAt: photo.capturedAt, locationName: photo.locationName,
                    planID: needsPlanClear ? nil : photo.planID,
                    excludedPlanIDs: photo.excludedPlanIDs.filter { $0 != id },
                    tags: photo.tags,
                    locationUpdatedAt: photo.effectiveLocationUpdatedAt,
                    planUpdatedAt: ts,
                    tagAddedAt: photo.tagAddedAt,
                    removedTags: photo.removedTags,
                    createdAt: photo.createdAt, updatedAt: ts
                )
            }
        }
    }

    @discardableResult
    public func upsertWishItem(_ item: PairWishItem) throws -> JournalSnapshot {
        let trimmedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedCompletedDayKey = Self.normalizedOptionalText(item.completedDayKey)
        let normalizedNote = Self.normalizedOptionalText(item.note)
        return try modify { snapshot in
            let existingIndex = snapshot.wishItems.firstIndex(where: { $0.id == item.id })
            let existing = existingIndex.map { snapshot.wishItems[$0] }
            let existingAt = existing?.updatedAt ?? .distantPast
            let deletedAt = snapshot.deletedWishItems[item.id] ?? .distantPast
            var floorDates: [Date] = [
                item.updatedAt,
                existingAt,
                deletedAt,
                existing?.effectiveDetailsUpdatedAt ?? .distantPast,
                existing?.effectiveCompletionUpdatedAt ?? .distantPast
            ]
            if let existing {
                floorDates.append(contentsOf: existing.linkedPhotoAddedAt.values)
                floorDates.append(contentsOf: existing.removedLinkedPhotoIDs.values)
            }
            let ts = Self.monotonicNow(after: floorDates)

            let detailsChanged = existing == nil
                || existing?.title != trimmedTitle
                || existing?.category != item.category
                || existing?.note != normalizedNote
            let completionChanged = existing == nil
                || existing?.isCompleted != item.isCompleted
                || existing?.completedDayKey != normalizedCompletedDayKey

            let existingPhotoSet = Set(existing?.linkedPhotoIDs ?? [])
            let nextPhotoSet = Set(item.linkedPhotoIDs)
            var nextAdded = existing?.linkedPhotoAddedAt ?? [:]
            var nextRemoved = existing?.removedLinkedPhotoIDs ?? [:]
            for (idx, photoID) in item.linkedPhotoIDs.enumerated() {
                nextRemoved[photoID] = nil
                if !existingPhotoSet.contains(photoID) {
                    nextAdded[photoID] = ts.addingTimeInterval(Double(idx) * 0.0001)
                } else if nextAdded[photoID] == nil {
                    nextAdded[photoID] = existing?.updatedAt ?? ts
                }
            }
            for removedID in existingPhotoSet where !nextPhotoSet.contains(removedID) {
                nextAdded[removedID] = nil
                nextRemoved[removedID] = ts
            }

            let stored = PairWishItem(
                id: item.id,
                pairID: item.pairID,
                title: trimmedTitle,
                category: item.category,
                isCompleted: item.isCompleted,
                completedDayKey: normalizedCompletedDayKey,
                linkedPhotoIDs: item.linkedPhotoIDs,
                linkedPhotoAddedAt: nextAdded,
                removedLinkedPhotoIDs: nextRemoved,
                note: normalizedNote,
                detailsUpdatedAt: detailsChanged ? ts : (existing?.effectiveDetailsUpdatedAt ?? ts),
                completionUpdatedAt: completionChanged ? ts : (existing?.effectiveCompletionUpdatedAt ?? ts),
                authorRole: item.authorRole,
                createdAt: existing?.createdAt ?? item.createdAt,
                updatedAt: ts
            )
            if let existingIndex {
                snapshot.wishItems[existingIndex] = stored
            } else {
                snapshot.wishItems.append(stored)
            }
            snapshot.deletedWishItems[item.id] = nil
        }
    }

    private static func updatedTagMetadata(
        existing: DayPhotoAttachment?,
        nextTags: [String],
        timestamp: Date
    ) -> (addedAt: [String: Date], removed: [String: Date]) {
        var addedAt = existing?.tagAddedAt ?? [:]
        var removed = existing?.removedTags ?? [:]
        let existingKeys = Set((existing?.tags ?? []).map { DayPhotoAttachment.tagFoldKey($0) })
        let nextKeys = Set(nextTags.map { DayPhotoAttachment.tagFoldKey($0) })

        for (idx, tag) in nextTags.enumerated() {
            let foldKey = DayPhotoAttachment.tagFoldKey(tag)
            removed[foldKey] = nil
            if !existingKeys.contains(foldKey) {
                addedAt[foldKey] = timestamp.addingTimeInterval(Double(idx) * 0.0001)
            } else if addedAt[foldKey] == nil {
                addedAt[foldKey] = existing?.updatedAt ?? timestamp
            }
        }
        for oldKey in existingKeys where !nextKeys.contains(oldKey) {
            addedAt[oldKey] = nil
            removed[oldKey] = timestamp
        }
        return (addedAt, removed)
    }

    @discardableResult
    public func deleteWishItem(id: UUID) throws -> JournalSnapshot {
        try modify { snapshot in
            guard let index = snapshot.wishItems.firstIndex(where: { $0.id == id }) else {
                throw JournalStoreError.recordNotFound
            }
            let existing = snapshot.wishItems.remove(at: index)
            snapshot.deletedWishItems[id] = Self.monotonicNow(
                after: existing.updatedAt, snapshot.deletedWishItems[id] ?? .distantPast
            )
        }
    }

    private static func normalizedOptionalText(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    @discardableResult
    public func applyMergedMutation(
        pairID: UUID?,
        keepManualID: UUID?,
        createManual: Bool,
        mergedStart: Date,
        mergedEnd: Date?,
        deleteManualIDs: [UUID],
        sessionOverrideUpdates: [UUID: SessionOverrideAction]
    ) throws -> JournalSnapshot {
        if let mergedEnd {
            guard mergedEnd > mergedStart else { throw JournalStoreError.invalidTimeRange }
        } else if keepManualID != nil || createManual {
            throw JournalStoreError.invalidTimeRange
        }
        for action in sessionOverrideUpdates.values {
            if case let .edited(startedAt, endedAt) = action, !(endedAt > startedAt) {
                throw JournalStoreError.invalidTimeRange
            }
        }
        return try modify { snapshot in
            var floors: [Date] = []
            if let keepManualID {
                guard let keep = snapshot.manualRecords.first(where: { $0.id == keepManualID }) else {
                    throw JournalStoreError.recordNotFound
                }
                floors.append(keep.updatedAt)
                if let prevDel = snapshot.deletedManualRecords[keepManualID] {
                    floors.append(prevDel)
                }
            }
            for delID in deleteManualIDs where delID != keepManualID {
                if let rec = snapshot.manualRecords.first(where: { $0.id == delID }) {
                    floors.append(rec.updatedAt)
                }
                if let prevDel = snapshot.deletedManualRecords[delID] {
                    floors.append(prevDel)
                }
            }
            for sid in sessionOverrideUpdates.keys {
                if let deletedAt = snapshot.deletedSessionOverrides[sid] { floors.append(deletedAt) }
                if let prevOv = snapshot.sessionOverrides[sid] {
                    floors.append(prevOv.updatedAt)
                }
            }
            let ts = Self.monotonicNow(after: floors)

            if let keepManualID, let mergedEnd,
               let idx = snapshot.manualRecords.firstIndex(where: { $0.id == keepManualID }) {
                let existing = snapshot.manualRecords[idx]
                snapshot.manualRecords[idx] = ManualEncounterRecord(
                    id: existing.id,
                    pairID: existing.pairID,
                    startedAt: mergedStart,
                    endedAt: mergedEnd,
                    createdAt: existing.createdAt,
                    updatedAt: ts
                )
                snapshot.deletedManualRecords[keepManualID] = nil
            } else if createManual, let mergedEnd {
                snapshot.manualRecords.append(ManualEncounterRecord(
                    id: UUID(),
                    pairID: pairID,
                    startedAt: mergedStart,
                    endedAt: mergedEnd,
                    createdAt: ts,
                    updatedAt: ts
                ))
            }

            let deleteSet = Set(deleteManualIDs.filter { $0 != keepManualID })
            if !deleteSet.isEmpty {
                snapshot.manualRecords.removeAll { deleteSet.contains($0.id) }
                for delID in deleteSet {
                    snapshot.deletedManualRecords[delID] = ts
                }
            }

            for (sid, action) in sessionOverrideUpdates {
                snapshot.deletedSessionOverrides[sid] = nil
                snapshot.sessionOverrides[sid] = SessionOverride(
                    sessionID: sid,
                    action: action,
                    updatedAt: ts,
                    pairID: pairID ?? snapshot.sessionOverrides[sid]?.pairID
                )
            }
        }
    }

    @discardableResult
    public func claimUnscopedEntries(for pairID: UUID) throws -> JournalSnapshot {
        try modify { $0 = $0.stampingUnscoped(with: pairID) }
    }

    @discardableResult
    public func prepareForPairTransition(from previousPairID: UUID?, to nextPairID: UUID?,
                                         resetCycleSharing: Bool = false) throws -> JournalSnapshot {
        try modify { snapshot in
            if let owner = previousPairID ?? nextPairID {
                snapshot = snapshot.stampingUnscoped(with: owner)
            }
            snapshot.roleCycles = resetCycleSharing ? [:] : snapshot.roleCycles.filter { $0.value.pairID == nextPairID }
            if previousPairID != nil && previousPairID != nextPairID {
                snapshot.roleCycles = [:]
                snapshot.roleProfiles = [:]
                snapshot.anniversary = nil
                snapshot.deletedMemoDays = [:]
                snapshot.deletedRoleMemoKeys = [:]
            }
        }
    }

    @discardableResult
    public func mergeRemote(_ remote: JournalSnapshot) throws -> (snapshot: JournalSnapshot, didChange: Bool) {
        try Self.lock.withLock { _ in
            let current = try read()
            let merged = JournalMerger.merge(local: current, remote: remote)
            guard merged != current else {
                return (current, false)
            }
            let data = try JSONEncoder().encode(merged)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: journalURL, options: Self.atomicWriteOptions)
            return (merged, true)
        }
    }

    private static func monotonicNow(after dates: Date...) -> Date {
        monotonicNow(after: dates)
    }

    private static func monotonicNow(after dates: [Date]) -> Date {
        let floor = dates.max() ?? .distantPast
        return max(Date(), floor.addingTimeInterval(0.001))
    }

    @discardableResult
    public func clearAll() throws -> JournalSnapshot {
        try Self.lock.withLock { _ in
            do {
                try FileManager.default.removeItem(at: journalURL)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                return JournalSnapshot()
            }
            return JournalSnapshot()
        }
    }

    private func read() throws -> JournalSnapshot {
        let data: Data
        do {
            data = try Data(contentsOf: journalURL)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return JournalSnapshot()
        }
        return try JSONDecoder().decode(JournalSnapshot.self, from: data)
    }

    private func modify(_ update: (inout JournalSnapshot) throws -> Void) throws -> JournalSnapshot {
        try Self.lock.withLock { _ in
            var snapshot = try read()
            try update(&snapshot)
            let data = try JSONEncoder().encode(snapshot)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: journalURL, options: Self.atomicWriteOptions)
            return snapshot
        }
    }
}
