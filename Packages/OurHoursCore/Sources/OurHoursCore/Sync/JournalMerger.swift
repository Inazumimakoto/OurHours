import Foundation

public enum JournalMerger {
    public static func merge(local: JournalSnapshot, remote: JournalSnapshot) -> JournalSnapshot {
        let manual = mergeManualRecords(local: local, remote: remote)
        let overrides = mergeOverrides(local: local, remote: remote)
        let memos = mergeMemoDictionary(
            localMemos: local.dailyMemos,
            remoteMemos: remote.dailyMemos,
            localTombstones: local.deletedMemoDays,
            remoteTombstones: remote.deletedMemoDays
        )
        let roleMemos = mergeMemoDictionary(
            localMemos: local.roleDailyMemos,
            remoteMemos: remote.roleDailyMemos,
            localTombstones: local.deletedRoleMemoKeys,
            remoteTombstones: remote.deletedRoleMemoKeys
        )
        let photos = mergeDayPhotos(local: local, remote: remote)
        let placeTags = mergeDayPlaceTags(local: local, remote: remote)
        let plans = mergePlanEvents(local: local, remote: remote)
        let wishes = mergeWishItems(local: local, remote: remote)
        return JournalSnapshot(
            manualRecords: manual.records,
            sessionOverrides: overrides.overrides,
            dailyMemos: memos.memos,
            deletedManualRecords: manual.tombstones,
            deletedMemoDays: memos.tombstones,
            deletedSessionOverrides: overrides.tombstones,
            roleCycles: local.roleCycles.merging(remote.roleCycles, uniquingKeysWith: SyncedCycleData.preferred),
            roleProfiles: local.roleProfiles.merging(remote.roleProfiles, uniquingKeysWith: preferredProfile),
            anniversary: preferredAnniversary(local.anniversary, remote.anniversary),
            dayPhotos: photos.items,
            deletedDayPhotos: photos.tombstones,
            dayPlaceTags: placeTags.items,
            deletedDayPlaceTags: placeTags.tombstones,
            roleDailyMemos: roleMemos.memos,
            deletedRoleMemoKeys: roleMemos.tombstones,
            planEvents: plans.items,
            deletedPlanEvents: plans.tombstones,
            wishItems: wishes.items,
            deletedWishItems: wishes.tombstones
        )
    }

    private static func preferredProfile(_ lhs: SyncedRoleProfile, _ rhs: SyncedRoleProfile) -> SyncedRoleProfile {
        let cosmetic = preferredCosmeticProfile(lhs, rhs)
        let plus = preferredPlusEntitlement(lhs.plusEntitlement, rhs.plusEntitlement)
        return SyncedRoleProfile(
            bubbleColor: cosmetic.bubbleColor,
            birthday: cosmetic.birthday,
            avatarAssetID: cosmetic.avatarAssetID,
            expression: cosmetic.expression,
            expressionRotationPool: cosmetic.expressionRotationPool,
            decorations: cosmetic.decorations,
            plusEntitlement: plus,
            updatedAt: cosmetic.updatedAt
        )
    }

    private static func preferredCosmeticProfile(_ lhs: SyncedRoleProfile, _ rhs: SyncedRoleProfile) -> SyncedRoleProfile {
        if abs(lhs.updatedAt.timeIntervalSince(rhs.updatedAt)) >= 0.0005 {
            return lhs.updatedAt > rhs.updatedAt ? lhs : rhs
        }
        if (lhs.birthday == nil) != (rhs.birthday == nil) {
            return lhs.birthday != nil ? lhs : rhs
        }
        if (lhs.avatarAssetID == nil) != (rhs.avatarAssetID == nil) {
            return lhs.avatarAssetID != nil ? lhs : rhs
        }
        if lhs.bubbleColor != rhs.bubbleColor {
            return lhs.bubbleColor.rawValue < rhs.bubbleColor.rawValue ? lhs : rhs
        }
        if let left = lhs.birthday, let right = rhs.birthday, left != right {
            return left < right ? lhs : rhs
        }
        if let left = lhs.avatarAssetID, let right = rhs.avatarAssetID, left != right {
            return left.uuidString < right.uuidString ? lhs : rhs
        }
        if lhs.expression != rhs.expression {
            return lhs.expression.rawValue < rhs.expression.rawValue ? lhs : rhs
        }
        let lhsPoolKey = lhs.expressionRotationPool.map(\.rawValue).joined(separator: ",")
        let rhsPoolKey = rhs.expressionRotationPool.map(\.rawValue).joined(separator: ",")
        if lhsPoolKey != rhsPoolKey {
            return lhsPoolKey < rhsPoolKey ? lhs : rhs
        }
        if lhs.decorations != rhs.decorations {
            return lhs.decorations.sortKey < rhs.decorations.sortKey ? lhs : rhs
        }
        return lhs.updatedAt > rhs.updatedAt ? lhs : rhs
    }

    private static func preferredPlusEntitlement(
        _ lhs: SyncedPlusEntitlement?,
        _ rhs: SyncedPlusEntitlement?
    ) -> SyncedPlusEntitlement? {
        guard let lhs else { return rhs }
        guard let rhs else { return lhs }
        if abs(lhs.updatedAt.timeIntervalSince(rhs.updatedAt)) >= 0.0005 {
            return lhs.updatedAt > rhs.updatedAt ? lhs : rhs
        }
        if lhs.isActive != rhs.isActive {
            return !lhs.isActive ? lhs : rhs
        }
        let lKind = lhs.kind?.rawValue ?? ""
        let rKind = rhs.kind?.rawValue ?? ""
        if lKind != rKind {
            return lKind < rKind ? lhs : rhs
        }
        if lhs.expiresAt != rhs.expiresAt {
            let lExpiry = lhs.expiresAt ?? .distantFuture
            let rExpiry = rhs.expiresAt ?? .distantFuture
            if lExpiry != rExpiry {
                return lExpiry > rExpiry ? lhs : rhs
            }
        }
        return lhs.updatedAt > rhs.updatedAt ? lhs : rhs
    }

    private static func preferredAnniversary(
        _ lhs: SyncedAnniversary?, _ rhs: SyncedAnniversary?
    ) -> SyncedAnniversary? {
        guard let lhs else { return rhs }
        guard let rhs else { return lhs }
        if abs(lhs.updatedAt.timeIntervalSince(rhs.updatedAt)) >= 0.0005 {
            return lhs.updatedAt > rhs.updatedAt ? lhs : rhs
        }
        switch (lhs.date, rhs.date) {
        case (.some, nil): return lhs
        case (nil, .some): return rhs
        case let (left?, right?) where left != right: return left < right ? lhs : rhs
        default: return lhs.updatedAt >= rhs.updatedAt ? lhs : rhs
        }
    }

    private static func mergeManualRecords(
        local: JournalSnapshot,
        remote: JournalSnapshot
    ) -> (records: [ManualEncounterRecord], tombstones: [UUID: Date]) {
        let result = mergeTimestampedItems(
            localItems: local.manualRecords,
            remoteItems: remote.manualRecords,
            localTombstones: local.deletedManualRecords,
            remoteTombstones: remote.deletedManualRecords,
            updatedAt: \.updatedAt,
            preferTieBreak: preferredManualRecord,
            sortOrder: {
                if $0.startedAt == $1.startedAt {
                    return $0.id.uuidString < $1.id.uuidString
                }
                return $0.startedAt < $1.startedAt
            }
        )
        return (result.items, result.tombstones)
    }

    private static func mergeDayPhotos(
        local: JournalSnapshot,
        remote: JournalSnapshot
    ) -> (items: [DayPhotoAttachment], tombstones: [UUID: Date]) {
        mergeTimestampedItems(
            localItems: local.dayPhotos,
            remoteItems: remote.dayPhotos,
            localTombstones: local.deletedDayPhotos,
            remoteTombstones: remote.deletedDayPhotos,
            updatedAt: \.updatedAt,
            combine: mergeDayPhotoPair,
            sortOrder: {
                if $0.dayKey != $1.dayKey { return $0.dayKey < $1.dayKey }
                if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                return $0.id.uuidString < $1.id.uuidString
            }
        )
    }

    private static func mergeDayPlaceTags(
        local: JournalSnapshot,
        remote: JournalSnapshot
    ) -> (items: [DayPlaceTag], tombstones: [UUID: Date]) {
        mergeTimestampedItems(
            localItems: local.dayPlaceTags,
            remoteItems: remote.dayPlaceTags,
            localTombstones: local.deletedDayPlaceTags,
            remoteTombstones: remote.deletedDayPlaceTags,
            updatedAt: \.updatedAt,
            preferTieBreak: preferredDayPlaceTag,
            sortOrder: {
                if $0.dayKey != $1.dayKey { return $0.dayKey < $1.dayKey }
                if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                return $0.id.uuidString < $1.id.uuidString
            }
        )
    }

    private static func mergePlanEvents(
        local: JournalSnapshot,
        remote: JournalSnapshot
    ) -> (items: [PairPlanEvent], tombstones: [UUID: Date]) {
        mergeTimestampedItems(
            localItems: local.planEvents,
            remoteItems: remote.planEvents,
            localTombstones: local.deletedPlanEvents,
            remoteTombstones: remote.deletedPlanEvents,
            updatedAt: \.updatedAt,
            combine: mergePlanEventPair,
            sortOrder: {
                if $0.startDayKey != $1.startDayKey { return $0.startDayKey < $1.startDayKey }
                if $0.endDayKey != $1.endDayKey { return $0.endDayKey < $1.endDayKey }
                if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                return $0.id.uuidString < $1.id.uuidString
            }
        )
    }

    private static func mergeWishItems(
        local: JournalSnapshot,
        remote: JournalSnapshot
    ) -> (items: [PairWishItem], tombstones: [UUID: Date]) {
        mergeTimestampedItems(
            localItems: local.wishItems,
            remoteItems: remote.wishItems,
            localTombstones: local.deletedWishItems,
            remoteTombstones: remote.deletedWishItems,
            updatedAt: \.updatedAt,
            combine: mergeWishItemPair,
            sortOrder: {
                if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                return $0.id.uuidString < $1.id.uuidString
            }
        )
    }

    private static func mergeTimestampedItems<Item: Identifiable>(
        localItems: [Item],
        remoteItems: [Item],
        localTombstones: [UUID: Date],
        remoteTombstones: [UUID: Date],
        updatedAt: (Item) -> Date,
        preferTieBreak: ((Item, Item) -> Item)? = nil,
        combine: ((Item, Item) -> Item)? = nil,
        sortOrder: (Item, Item) -> Bool
    ) -> (items: [Item], tombstones: [UUID: Date]) where Item.ID == UUID {
        var itemsByID: [UUID: Item] = [:]
        for item in localItems + remoteItems {
            if let existing = itemsByID[item.id] {
                if let combine {
                    itemsByID[item.id] = combine(existing, item)
                } else {
                    let lhsDate = updatedAt(existing)
                    let rhsDate = updatedAt(item)
                    if abs(lhsDate.timeIntervalSince(rhsDate)) >= 0.0005 {
                        itemsByID[item.id] = lhsDate > rhsDate ? existing : item
                    } else if let preferTieBreak {
                        itemsByID[item.id] = preferTieBreak(existing, item)
                    } else {
                        itemsByID[item.id] = existing
                    }
                }
            } else {
                itemsByID[item.id] = item
            }
        }

        let tombstonesByID = localTombstones.merging(remoteTombstones, uniquingKeysWith: max)
        let allIDs = Set(itemsByID.keys).union(tombstonesByID.keys)
        var kept: [Item] = []
        var keptTombstones: [UUID: Date] = [:]

        for id in allIDs {
            let item = itemsByID[id]
            let deletedAt = tombstonesByID[id]
            if let deletedAt, item == nil || deletedAt >= updatedAt(item!) {
                keptTombstones[id] = deletedAt
            } else if let item {
                kept.append(item)
            }
        }

        kept.sort(by: sortOrder)
        return (kept, keptTombstones)
    }

    private static func mergeDayPhotoPair(
        _ lhs: DayPhotoAttachment,
        _ rhs: DayPhotoAttachment
    ) -> DayPhotoAttachment {
        if lhs == rhs { return lhs }

        let locWinner: DayPhotoAttachment
        let locDiff = lhs.effectiveLocationUpdatedAt.timeIntervalSince(rhs.effectiveLocationUpdatedAt)
        if abs(locDiff) >= 0.0005 {
            locWinner = locDiff > 0 ? lhs : rhs
        } else {
            locWinner = preferredDayPhotoLocation(lhs, rhs)
        }

        let planWinner: DayPhotoAttachment
        let planDiff = lhs.effectivePlanUpdatedAt.timeIntervalSince(rhs.effectivePlanUpdatedAt)
        if abs(planDiff) >= 0.0005 {
            planWinner = planDiff > 0 ? lhs : rhs
        } else {
            planWinner = preferredDayPhotoPlan(lhs, rhs)
        }

        var tagCandidates: [String: (label: String, addedAt: Date)] = [:]
        func ingestTags(from photo: DayPhotoAttachment) {
            for tag in photo.tags {
                let foldKey = DayPhotoAttachment.tagFoldKey(tag)
                let ts = photo.tagAddedAt[foldKey] ?? photo.tagAddedAt[tag] ?? photo.updatedAt
                if let existing = tagCandidates[foldKey] {
                    let diff = existing.addedAt.timeIntervalSince(ts)
                    if abs(diff) >= 0.0005 {
                        if ts > existing.addedAt {
                            tagCandidates[foldKey] = (tag, ts)
                        }
                    } else if tag < existing.label {
                        tagCandidates[foldKey] = (tag, max(existing.addedAt, ts))
                    }
                } else {
                    tagCandidates[foldKey] = (tag, ts)
                }
            }
        }
        ingestTags(from: lhs)
        ingestTags(from: rhs)

        var mergedRemovedTags: [String: Date] = [:]
        for (rawKey, date) in lhs.removedTags {
            let foldKey = DayPhotoAttachment.tagFoldKey(rawKey)
            mergedRemovedTags[foldKey] = max(mergedRemovedTags[foldKey] ?? .distantPast, date)
        }
        for (rawKey, date) in rhs.removedTags {
            let foldKey = DayPhotoAttachment.tagFoldKey(rawKey)
            mergedRemovedTags[foldKey] = max(mergedRemovedTags[foldKey] ?? .distantPast, date)
        }

        var keptTagMap: [String: (label: String, addedAt: Date)] = [:]
        var keptTagAddedAt: [String: Date] = [:]
        var keptRemovedTags: [String: Date] = [:]
        let allTagKeys = Set(tagCandidates.keys).union(mergedRemovedTags.keys)
        for foldKey in allTagKeys {
            let candidate = tagCandidates[foldKey]
            let removedAt = mergedRemovedTags[foldKey]
            if let removedAt, candidate == nil || removedAt >= candidate!.addedAt {
                keptRemovedTags[foldKey] = removedAt
            } else if let candidate {
                keptTagMap[foldKey] = candidate
                keptTagAddedAt[foldKey] = candidate.addedAt
            }
        }

        let lhsTagMaxAt = max(
            lhs.tagAddedAt.values.max() ?? .distantPast,
            lhs.removedTags.values.max() ?? .distantPast,
            lhs.tags.isEmpty ? .distantPast : lhs.updatedAt
        )
        let rhsTagMaxAt = max(
            rhs.tagAddedAt.values.max() ?? .distantPast,
            rhs.removedTags.values.max() ?? .distantPast,
            rhs.tags.isEmpty ? .distantPast : rhs.updatedAt
        )
        let primaryTagSide: DayPhotoAttachment
        let tagMaxDiff = lhsTagMaxAt.timeIntervalSince(rhsTagMaxAt)
        if abs(tagMaxDiff) >= 0.0005 {
            primaryTagSide = tagMaxDiff > 0 ? lhs : rhs
        } else if lhs.tags.count != rhs.tags.count {
            primaryTagSide = lhs.tags.count > rhs.tags.count ? lhs : rhs
        } else {
            primaryTagSide = lhs.tags.joined(separator: ",") <= rhs.tags.joined(separator: ",") ? lhs : rhs
        }

        var orderedTags: [String] = []
        var emittedTagKeys = Set<String>()
        for rawTag in primaryTagSide.tags {
            let foldKey = DayPhotoAttachment.tagFoldKey(rawTag)
            if let kept = keptTagMap[foldKey], emittedTagKeys.insert(foldKey).inserted {
                orderedTags.append(kept.label)
            }
        }
        let extraTags = keptTagMap
            .filter { !emittedTagKeys.contains($0.key) }
            .sorted {
                if abs($0.value.addedAt.timeIntervalSince($1.value.addedAt)) >= 0.0005 {
                    return $0.value.addedAt < $1.value.addedAt
                }
                return $0.key < $1.key
            }
        orderedTags.append(contentsOf: extraTags.map(\.value.label))

        let base = lhs.createdAt <= rhs.createdAt ? lhs : rhs
        let other = lhs.createdAt <= rhs.createdAt ? rhs : lhs
        let mergedLocationAt = max(lhs.effectiveLocationUpdatedAt, rhs.effectiveLocationUpdatedAt)
        let mergedPlanAt = max(lhs.effectivePlanUpdatedAt, rhs.effectivePlanUpdatedAt)
        let mergedUpdatedAt = max(lhs.updatedAt, rhs.updatedAt)

        let linkedDayKeyAddedAt = lhs.linkedDayKeyAddedAt.merging(rhs.linkedDayKeyAddedAt, uniquingKeysWith: max)
        let removedLinkedDayKeys = lhs.removedLinkedDayKeys.merging(rhs.removedLinkedDayKeys, uniquingKeysWith: max)
        let linkedDayKeys = lhs.linkedDayKeys.union(rhs.linkedDayKeys).filter { key in
            guard let removed = removedLinkedDayKeys[key] else { return true }
            return (linkedDayKeyAddedAt[key] ?? .distantPast) > removed
        }
        let linkedPlanAddedAt = lhs.linkedPlanAddedAt.merging(rhs.linkedPlanAddedAt, uniquingKeysWith: max)
        let removedLinkedPlans = lhs.removedLinkedPlans.merging(rhs.removedLinkedPlans, uniquingKeysWith: max)
        let linkedPlanIDs = lhs.linkedPlanIDs.union(rhs.linkedPlanIDs).filter { key in
            guard let removed = removedLinkedPlans[key] else { return true }
            return (linkedPlanAddedAt[key] ?? .distantPast) > removed
        }
        let removedPlanIDs = Set(removedLinkedPlans.keys).subtracting(linkedPlanIDs)
        let exclusions = Set(planWinner.excludedPlanIDs).union(removedPlanIDs).subtracting(linkedPlanIDs)
        let linkedPlaceTagAddedAt = lhs.linkedPlaceTagAddedAt.merging(rhs.linkedPlaceTagAddedAt, uniquingKeysWith: max)
        let removedLinkedPlaceTags = lhs.removedLinkedPlaceTags.merging(rhs.removedLinkedPlaceTags, uniquingKeysWith: max)
        let linkedPlaceTagIDs = lhs.linkedPlaceTagIDs.union(rhs.linkedPlaceTagIDs).filter { key in
            guard let removed = removedLinkedPlaceTags[key] else { return true }
            return (linkedPlaceTagAddedAt[key] ?? .distantPast) > removed
        }

        return DayPhotoAttachment(
            id: base.id,
            pairID: base.pairID ?? other.pairID,
            dayKey: base.dayKey,
            authorRole: base.authorRole ?? other.authorRole,
            mediaKind: base.mediaKind,
            durationSeconds: base.durationSeconds ?? other.durationSeconds,
            linkedDayKeys: linkedDayKeys,
            linkedDayKeyAddedAt: linkedDayKeyAddedAt,
            removedLinkedDayKeys: removedLinkedDayKeys,
            linkedPlanIDs: linkedPlanIDs,
            linkedPlanAddedAt: linkedPlanAddedAt,
            removedLinkedPlans: removedLinkedPlans,
            linkedPlaceTagIDs: linkedPlaceTagIDs,
            linkedPlaceTagAddedAt: linkedPlaceTagAddedAt,
            removedLinkedPlaceTags: removedLinkedPlaceTags,
            contentFingerprint: [base.contentFingerprint, other.contentFingerprint].compactMap { $0 }.min(),
            thumbnailAssetID: base.thumbnailAssetID ?? other.thumbnailAssetID,
            placeTagID: locWinner.placeTagID,
            coordinate: locWinner.coordinate,
            capturedAt: base.capturedAt ?? other.capturedAt,
            locationName: locWinner.locationName,
            planID: planWinner.planID,
            excludedPlanIDs: exclusions.sorted { $0.uuidString < $1.uuidString },
            tags: orderedTags,
            locationUpdatedAt: (lhs.locationUpdatedAt != nil || rhs.locationUpdatedAt != nil || locWinner != planWinner) ? mergedLocationAt : nil,
            planUpdatedAt: (lhs.planUpdatedAt != nil || rhs.planUpdatedAt != nil || locWinner != planWinner) ? mergedPlanAt : nil,
            tagAddedAt: keptTagAddedAt,
            removedTags: keptRemovedTags,
            createdAt: min(lhs.createdAt, rhs.createdAt),
            updatedAt: mergedUpdatedAt
        )
    }

    private static func preferredDayPhotoLocation(
        _ lhs: DayPhotoAttachment,
        _ rhs: DayPhotoAttachment
    ) -> DayPhotoAttachment {
        if (lhs.placeTagID == nil) != (rhs.placeTagID == nil) {
            return lhs.placeTagID != nil ? lhs : rhs
        }
        if (lhs.coordinate == nil) != (rhs.coordinate == nil) {
            return lhs.coordinate != nil ? lhs : rhs
        }
        if (lhs.locationName ?? "") != (rhs.locationName ?? "") {
            return (lhs.locationName ?? "") >= (rhs.locationName ?? "") ? lhs : rhs
        }
        return lhs.createdAt <= rhs.createdAt ? lhs : rhs
    }

    private static func preferredDayPhotoPlan(
        _ lhs: DayPhotoAttachment,
        _ rhs: DayPhotoAttachment
    ) -> DayPhotoAttachment {
        if (lhs.planID == nil) != (rhs.planID == nil) {
            return lhs.planID != nil ? lhs : rhs
        }
        if let lp = lhs.planID, let rp = rhs.planID, lp != rp {
            return lp.uuidString < rp.uuidString ? lhs : rhs
        }
        let lEx = lhs.excludedPlanIDs.map(\.uuidString).sorted().joined(separator: ",")
        let rEx = rhs.excludedPlanIDs.map(\.uuidString).sorted().joined(separator: ",")
        if lEx != rEx {
            return lEx < rEx ? lhs : rhs
        }
        return lhs.createdAt <= rhs.createdAt ? lhs : rhs
    }

    private static func mergePlanEventPair(
        _ lhs: PairPlanEvent,
        _ rhs: PairPlanEvent
    ) -> PairPlanEvent {
        if lhs == rhs { return lhs }

        let detailsWinner: PairPlanEvent
        let detailsDiff = lhs.effectiveDetailsUpdatedAt.timeIntervalSince(rhs.effectiveDetailsUpdatedAt)
        if abs(detailsDiff) >= 0.0005 {
            detailsWinner = detailsDiff > 0 ? lhs : rhs
        } else {
            detailsWinner = preferredPlanEvent(lhs, rhs)
        }

        var itemCandidates: [UUID: (item: PairPlanChecklistItem, updatedAt: Date, createdAt: Date)] = [:]
        func ingestChecklist(from event: PairPlanEvent) {
            for (idx, item) in event.checklist.enumerated() {
                let itemUpdatedAt = item.updatedAt ?? event.updatedAt
                let itemCreatedAt = item.createdAt ?? event.createdAt.addingTimeInterval(Double(idx) * 0.0001)
                let normalized = PairPlanChecklistItem(
                    id: item.id,
                    title: item.title,
                    isDone: item.isDone,
                    kind: item.kind,
                    createdAt: item.createdAt,
                    updatedAt: item.updatedAt ?? event.updatedAt
                )
                if let existing = itemCandidates[item.id] {
                    let diff = existing.updatedAt.timeIntervalSince(itemUpdatedAt)
                    if abs(diff) >= 0.0005 {
                        if itemUpdatedAt > existing.updatedAt {
                            let mergedCreated = minOptionalDate(existing.item.createdAt, normalized.createdAt)
                            itemCandidates[item.id] = (
                                PairPlanChecklistItem(
                                    id: normalized.id,
                                    title: normalized.title,
                                    isDone: normalized.isDone,
                                    kind: normalized.kind,
                                    createdAt: mergedCreated,
                                    updatedAt: itemUpdatedAt
                                ),
                                itemUpdatedAt,
                                min(existing.createdAt, itemCreatedAt)
                            )
                        } else {
                            let mergedCreated = minOptionalDate(existing.item.createdAt, normalized.createdAt)
                            itemCandidates[item.id] = (
                                PairPlanChecklistItem(
                                    id: existing.item.id,
                                    title: existing.item.title,
                                    isDone: existing.item.isDone,
                                    kind: existing.item.kind,
                                    createdAt: mergedCreated,
                                    updatedAt: existing.updatedAt
                                ),
                                existing.updatedAt,
                                min(existing.createdAt, itemCreatedAt)
                            )
                        }
                    } else {
                        let preferred = preferredChecklistItem(existing.item, normalized)
                        let mergedCreated = minOptionalDate(existing.item.createdAt, normalized.createdAt)
                        let mergedAt = max(existing.updatedAt, itemUpdatedAt)
                        itemCandidates[item.id] = (
                            PairPlanChecklistItem(
                                id: preferred.id,
                                title: preferred.title,
                                isDone: preferred.isDone,
                                kind: preferred.kind,
                                createdAt: mergedCreated,
                                updatedAt: mergedAt
                            ),
                            mergedAt,
                            min(existing.createdAt, itemCreatedAt)
                        )
                    }
                } else {
                    itemCandidates[item.id] = (normalized, itemUpdatedAt, itemCreatedAt)
                }
            }
        }
        ingestChecklist(from: lhs)
        ingestChecklist(from: rhs)

        let mergedDeleted = lhs.deletedChecklistItemIDs.merging(rhs.deletedChecklistItemIDs, uniquingKeysWith: max)
        let allItemIDs = Set(itemCandidates.keys).union(mergedDeleted.keys)
        var keptItems: [(item: PairPlanChecklistItem, sortDate: Date)] = []
        var keptDeleted: [UUID: Date] = [:]

        for id in allItemIDs {
            let candidate = itemCandidates[id]
            let deletedAt = mergedDeleted[id]
            if let deletedAt, candidate == nil || deletedAt >= candidate!.updatedAt {
                keptDeleted[id] = deletedAt
            } else if let candidate {
                keptItems.append((candidate.item, candidate.createdAt))
            }
        }

        keptItems.sort {
            if abs($0.sortDate.timeIntervalSince($1.sortDate)) >= 0.00005 {
                return $0.sortDate < $1.sortDate
            }
            return $0.item.id.uuidString < $1.item.id.uuidString
        }

        let base = lhs.createdAt <= rhs.createdAt ? lhs : rhs
        let other = lhs.createdAt <= rhs.createdAt ? rhs : lhs
        let mergedDetailsAt = max(lhs.effectiveDetailsUpdatedAt, rhs.effectiveDetailsUpdatedAt)
        let mergedUpdatedAt = max(lhs.updatedAt, rhs.updatedAt)

        return PairPlanEvent(
            id: base.id,
            pairID: base.pairID ?? other.pairID,
            title: detailsWinner.title,
            startDayKey: detailsWinner.startDayKey,
            endDayKey: detailsWinner.endDayKey,
            icon: detailsWinner.icon,
            memo: detailsWinner.memo,
            checklist: keptItems.map(\.item),
            deletedChecklistItemIDs: keptDeleted,
            detailsUpdatedAt: mergedDetailsAt,
            authorRole: base.authorRole ?? other.authorRole,
            createdAt: min(lhs.createdAt, rhs.createdAt),
            updatedAt: mergedUpdatedAt
        )
    }

    private static func preferredChecklistItem(
        _ lhs: PairPlanChecklistItem,
        _ rhs: PairPlanChecklistItem
    ) -> PairPlanChecklistItem {
        if lhs.isDone != rhs.isDone {
            return lhs.isDone ? lhs : rhs
        }
        if lhs.title != rhs.title {
            return lhs.title < rhs.title ? lhs : rhs
        }
        if lhs.kind != rhs.kind {
            return lhs.kind.rawValue < rhs.kind.rawValue ? lhs : rhs
        }
        return lhs
    }

    private static func mergeWishItemPair(
        _ lhs: PairWishItem,
        _ rhs: PairWishItem
    ) -> PairWishItem {
        if lhs == rhs { return lhs }

        let detailsWinner: PairWishItem
        let detailsDiff = lhs.effectiveDetailsUpdatedAt.timeIntervalSince(rhs.effectiveDetailsUpdatedAt)
        if abs(detailsDiff) >= 0.0005 {
            detailsWinner = detailsDiff > 0 ? lhs : rhs
        } else {
            detailsWinner = preferredWishItemDetails(lhs, rhs)
        }

        let completionWinner: PairWishItem
        let completionDiff = lhs.effectiveCompletionUpdatedAt.timeIntervalSince(rhs.effectiveCompletionUpdatedAt)
        if abs(completionDiff) >= 0.0005 {
            completionWinner = completionDiff > 0 ? lhs : rhs
        } else {
            completionWinner = preferredWishItemCompletion(lhs, rhs)
        }

        var addedPhotos: [UUID: Date] = [:]
        for photoID in lhs.linkedPhotoIDs {
            let ts = lhs.linkedPhotoAddedAt[photoID] ?? lhs.updatedAt
            addedPhotos[photoID] = max(addedPhotos[photoID] ?? .distantPast, ts)
        }
        for photoID in rhs.linkedPhotoIDs {
            let ts = rhs.linkedPhotoAddedAt[photoID] ?? rhs.updatedAt
            addedPhotos[photoID] = max(addedPhotos[photoID] ?? .distantPast, ts)
        }

        let removedPhotos = lhs.removedLinkedPhotoIDs.merging(rhs.removedLinkedPhotoIDs, uniquingKeysWith: max)
        let allPhotoIDs = Set(addedPhotos.keys).union(removedPhotos.keys)
        var keptPhotoEntries: [(id: UUID, addedAt: Date)] = []
        var keptAddedPhotos: [UUID: Date] = [:]
        var keptRemovedPhotos: [UUID: Date] = [:]

        for photoID in allPhotoIDs {
            let addedAt = addedPhotos[photoID]
            let removedAt = removedPhotos[photoID]
            if let removedAt, addedAt == nil || removedAt >= addedAt! {
                keptRemovedPhotos[photoID] = removedAt
            } else if let addedAt {
                keptPhotoEntries.append((photoID, addedAt))
                keptAddedPhotos[photoID] = addedAt
            }
        }
        keptPhotoEntries.sort {
            if abs($0.addedAt.timeIntervalSince($1.addedAt)) >= 0.0005 {
                return $0.addedAt < $1.addedAt
            }
            return $0.id.uuidString < $1.id.uuidString
        }

        let base = lhs.createdAt <= rhs.createdAt ? lhs : rhs
        let other = lhs.createdAt <= rhs.createdAt ? rhs : lhs
        let mergedDetailsAt = max(lhs.effectiveDetailsUpdatedAt, rhs.effectiveDetailsUpdatedAt)
        let mergedCompletionAt = max(lhs.effectiveCompletionUpdatedAt, rhs.effectiveCompletionUpdatedAt)
        let mergedUpdatedAt = max(lhs.updatedAt, rhs.updatedAt)

        return PairWishItem(
            id: base.id,
            pairID: base.pairID ?? other.pairID,
            title: detailsWinner.title,
            category: detailsWinner.category,
            isCompleted: completionWinner.isCompleted,
            completedDayKey: completionWinner.completedDayKey,
            linkedPhotoIDs: keptPhotoEntries.map(\.id),
            linkedPhotoAddedAt: keptAddedPhotos,
            removedLinkedPhotoIDs: keptRemovedPhotos,
            note: detailsWinner.note,
            detailsUpdatedAt: mergedDetailsAt,
            completionUpdatedAt: mergedCompletionAt,
            authorRole: base.authorRole ?? other.authorRole,
            createdAt: min(lhs.createdAt, rhs.createdAt),
            updatedAt: mergedUpdatedAt
        )
    }

    private static func preferredWishItemDetails(
        _ lhs: PairWishItem,
        _ rhs: PairWishItem
    ) -> PairWishItem {
        if lhs.title != rhs.title {
            return lhs.title < rhs.title ? lhs : rhs
        }
        if lhs.category != rhs.category {
            return lhs.category.rawValue < rhs.category.rawValue ? lhs : rhs
        }
        if (lhs.note ?? "") != (rhs.note ?? "") {
            return (lhs.note ?? "") >= (rhs.note ?? "") ? lhs : rhs
        }
        return lhs.createdAt <= rhs.createdAt ? lhs : rhs
    }

    private static func preferredWishItemCompletion(
        _ lhs: PairWishItem,
        _ rhs: PairWishItem
    ) -> PairWishItem {
        if lhs.isCompleted != rhs.isCompleted {
            return lhs.isCompleted ? lhs : rhs
        }
        if (lhs.completedDayKey == nil) != (rhs.completedDayKey == nil) {
            return lhs.completedDayKey != nil ? lhs : rhs
        }
        if let lKey = lhs.completedDayKey, let rKey = rhs.completedDayKey, lKey != rKey {
            return lKey < rKey ? lhs : rhs
        }
        return lhs.createdAt <= rhs.createdAt ? lhs : rhs
    }

    private static func minOptionalDate(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case let (l?, r?): min(l, r)
        case let (l?, nil): l
        case let (nil, r?): r
        case (nil, nil): nil
        }
    }

    private static func preferredManualRecord(
        _ lhs: ManualEncounterRecord,
        _ rhs: ManualEncounterRecord
    ) -> ManualEncounterRecord {
        if lhs.createdAt != rhs.createdAt {
            return lhs.createdAt < rhs.createdAt ? lhs : rhs
        }
        if lhs.startedAt != rhs.startedAt {
            return lhs.startedAt < rhs.startedAt ? lhs : rhs
        }
        return lhs.endedAt <= rhs.endedAt ? lhs : rhs
    }

    private static func preferredDayPlaceTag(
        _ lhs: DayPlaceTag,
        _ rhs: DayPlaceTag
    ) -> DayPlaceTag {
        if (lhs.coordinate == nil) != (rhs.coordinate == nil) {
            return lhs.coordinate != nil ? lhs : rhs
        }
        if lhs.name != rhs.name {
            return lhs.name <= rhs.name ? lhs : rhs
        }
        return lhs.createdAt <= rhs.createdAt ? lhs : rhs
    }

    private static func preferredPlanEvent(
        _ lhs: PairPlanEvent,
        _ rhs: PairPlanEvent
    ) -> PairPlanEvent {
        if lhs.title != rhs.title {
            return lhs.title < rhs.title ? lhs : rhs
        }
        if lhs.startDayKey != rhs.startDayKey {
            return lhs.startDayKey < rhs.startDayKey ? lhs : rhs
        }
        if lhs.endDayKey != rhs.endDayKey {
            return lhs.endDayKey < rhs.endDayKey ? lhs : rhs
        }
        if (lhs.memo ?? "") != (rhs.memo ?? "") {
            return (lhs.memo ?? "") >= (rhs.memo ?? "") ? lhs : rhs
        }
        if lhs.checklist.count != rhs.checklist.count {
            return lhs.checklist.count > rhs.checklist.count ? lhs : rhs
        }
        return lhs.createdAt <= rhs.createdAt ? lhs : rhs
    }

    private static func mergeOverrides(
        local: JournalSnapshot,
        remote: JournalSnapshot
    ) -> (overrides: [UUID: SessionOverride], tombstones: [UUID: Date]) {
        var overrides = local.sessionOverrides.merging(remote.sessionOverrides) { lhs, rhs in
            let winner = preferredOverride(lhs, rhs)
            return SessionOverride(sessionID: winner.sessionID, action: winner.action, updatedAt: winner.updatedAt,
                                   pairID: winner.pairID ?? lhs.pairID ?? rhs.pairID)
        }
        var tombstones = local.deletedSessionOverrides.merging(remote.deletedSessionOverrides, uniquingKeysWith: max)
        for (id, deletedAt) in tombstones {
            if let entry = overrides[id], entry.updatedAt > deletedAt {
                tombstones[id] = nil
            } else {
                overrides[id] = nil
            }
        }
        return (overrides, tombstones)
    }

    private static func preferredOverride(_ lhs: SessionOverride, _ rhs: SessionOverride) -> SessionOverride {
        if abs(lhs.updatedAt.timeIntervalSince(rhs.updatedAt)) >= 0.0005 {
            return lhs.updatedAt > rhs.updatedAt ? lhs : rhs
        }
        switch (lhs.action, rhs.action) {
        case (.edited, .deleted), (.edited, .adjustedStart), (.adjustedStart, .deleted):
            return lhs
        case (.deleted, .edited), (.adjustedStart, .edited), (.deleted, .adjustedStart):
            return rhs
        case let (.edited(ls, le), .edited(rs, re)):
            if ls != rs { return ls < rs ? lhs : rhs }
            if le != re { return le < re ? lhs : rhs }
            return lhs.updatedAt >= rhs.updatedAt ? lhs : rhs
        case let (.adjustedStart(ls), .adjustedStart(rs)):
            if ls != rs { return ls < rs ? lhs : rhs }
            return lhs.updatedAt >= rhs.updatedAt ? lhs : rhs
        case (.deleted, .deleted):
            return lhs.updatedAt >= rhs.updatedAt ? lhs : rhs
        }
    }

    private static func mergeMemoDictionary(
        localMemos: [String: DailyMemo],
        remoteMemos: [String: DailyMemo],
        localTombstones: [String: Date],
        remoteTombstones: [String: Date]
    ) -> (memos: [String: DailyMemo], tombstones: [String: Date]) {
        var memosByKey = localMemos
        for (key, candidate) in remoteMemos {
            if let existing = memosByKey[key] {
                let winner = preferredMemo(existing, candidate)
                memosByKey[key] = DailyMemo(
                    dayKey: winner.dayKey,
                    text: winner.text,
                    updatedAt: winner.updatedAt,
                    pairID: winner.pairID ?? existing.pairID ?? candidate.pairID,
                    authorRole: winner.authorRole ?? existing.authorRole ?? candidate.authorRole
                )
            } else {
                memosByKey[key] = candidate
            }
        }

        let tombstonesByKey = localTombstones.merging(remoteTombstones, uniquingKeysWith: max)
        let allKeys = Set(memosByKey.keys).union(tombstonesByKey.keys)
        var keptMemos: [String: DailyMemo] = [:]
        var keptTombstones: [String: Date] = [:]

        for key in allKeys {
            let memo = memosByKey[key]
            let deletedAt = tombstonesByKey[key]
            if let deletedAt, memo == nil || deletedAt >= memo!.updatedAt {
                keptTombstones[key] = deletedAt
            } else if let memo {
                keptMemos[key] = memo
            }
        }
        return (keptMemos, keptTombstones)
    }

    private static func preferredMemo(_ lhs: DailyMemo, _ rhs: DailyMemo) -> DailyMemo {
        if abs(lhs.updatedAt.timeIntervalSince(rhs.updatedAt)) >= 0.0005 {
            return lhs.updatedAt > rhs.updatedAt ? lhs : rhs
        }
        return lhs.text <= rhs.text ? lhs : rhs
    }
}
