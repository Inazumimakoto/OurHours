import Foundation
import Testing
@testable import OurHoursCore

struct PairPlanEventTests {
    @Test func legacyPayloadsDecodeWithoutPlanFields() throws {
        let legacySnapshotJSON = """
        {
          "manualRecords": [],
          "sessionOverrides": [],
          "dailyMemos": {},
          "deletedManualRecords": [],
          "deletedSessionOverrides": [],
          "deletedMemoDays": {},
          "roleProfiles": {},
          "dayPhotos": [
            {
              "id": "22222222-2222-2222-2222-222222222222",
              "dayKey": "2026-11-20",
              "createdAt": 100,
              "updatedAt": 100
            }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(JournalSnapshot.self, from: Data(legacySnapshotJSON.utf8))
        #expect(decoded.planEvents.isEmpty)
        #expect(decoded.deletedPlanEvents.isEmpty)
        #expect(decoded.dayPhotos.count == 1)
        #expect(decoded.dayPhotos.first?.planID == nil)
        #expect(decoded.dayPhotos.first?.excludedPlanIDs.isEmpty == true)
    }

    @Test func planEventNormalizesRangeAndComputesLifecycleAndLabels() {
        let plan = PairPlanEvent(
            title: "京都旅行",
            startDayKey: "2026-11-25",
            endDayKey: "2026-11-22",
            icon: .trip
        )
        #expect(plan.startDayKey == "2026-11-22")
        #expect(plan.endDayKey == "2026-11-25")
        #expect(!plan.isSingleDay)
        #expect(plan.spanDayCount == 4)
        #expect(plan.contains(dayKey: "2026-11-23"))
        #expect(!plan.contains(dayKey: "2026-11-26"))
        #expect(plan.overlaps(monthKey: "2026-11"))
        #expect(!plan.overlaps(monthKey: "2026-12"))
        #expect(plan.formattedDateRange == "11月22日〜25日")

        #expect(plan.lifecycleStatus(asOfDayKey: "2026-11-20") == .upcoming)
        #expect(plan.daysUntilStart(asOfDayKey: "2026-11-20") == 2)
        #expect(plan.lifecycleStatus(asOfDayKey: "2026-11-23") == .ongoing)
        #expect(plan.lifecycleStatus(asOfDayKey: "2026-11-26") == .past)

        let crossYear = PairPlanEvent(
            title: "年末年始",
            startDayKey: "2026-12-30",
            endDayKey: "2027-01-02",
            icon: .stay
        )
        #expect(crossYear.overlaps(monthKey: "2026-12"))
        #expect(crossYear.overlaps(monthKey: "2027-01"))
        #expect(crossYear.formattedDateRange == "2026年12月30日〜2027年1月2日")
    }

    @Test func journalStorePersistsPlansAndUpdatesAndPreservesPhotoPlanAssignments() throws {
        let directory = URL.temporaryDirectory.appendingPathComponent("PairPlanStore-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = JournalStore(directory: directory)
        let pairID = UUID()

        let plan = PairPlanEvent(
            pairID: pairID,
            title: "  箱根温泉  ",
            startDayKey: "2026-11-28",
            endDayKey: "2026-11-29",
            icon: .stay,
            memo: "  露天風呂  ",
            checklist: [
                PairPlanChecklistItem(title: "  切符予約 ", isDone: true),
                PairPlanChecklistItem(title: "   ", isDone: false)
            ],
            authorRole: .partnerA
        )
        let afterUpsert = try store.upsertPlanEvent(plan)
        #expect(afterUpsert.planEvents.count == 1)
        #expect(afterUpsert.planEvents.first?.title == "箱根温泉")
        #expect(afterUpsert.planEvents.first?.memo == "露天風呂")
        #expect(afterUpsert.planEvents.first?.checklist.count == 1)
        #expect(afterUpsert.planEvents.first?.checklist.first?.title == "切符予約")
        #expect(afterUpsert.planEvents.first?.checklist.first?.kind == .todo)

        let categorized = PairPlanEvent(
            id: plan.id,
            pairID: pairID,
            title: "箱根温泉",
            startDayKey: "2026-11-28",
            endDayKey: "2026-11-29",
            icon: .stay,
            checklist: [
                PairPlanChecklistItem(title: "温泉めぐり", isDone: false, kind: .todo),
                PairPlanChecklistItem(title: "歯ブラシ", isDone: true, kind: .packing)
            ],
            authorRole: .partnerA
        )
        let afterCategories = try store.upsertPlanEvent(categorized)
        #expect(afterCategories.planEvents.first?.todoItems.map(\.title) == ["温泉めぐり"])
        #expect(afterCategories.planEvents.first?.packingItems.map(\.title) == ["歯ブラシ"])

        // Legacy checklist items without "kind" decode as .todo
        let legacyChecklistJSON = """
        {
          "id": "33333333-3333-3333-3333-333333333333",
          "title": "ランチ",
          "isDone": false
        }
        """
        let decodedLegacyItem = try JSONDecoder().decode(PairPlanChecklistItem.self, from: Data(legacyChecklistJSON.utf8))
        #expect(decodedLegacyItem.kind == .todo)

        let coord = GeoCoordinate(latitude: 35.2323, longitude: 139.1069)
        let photo = DayPhotoAttachment(
            pairID: pairID,
            dayKey: "2026-11-28",
            coordinate: coord,
            planID: plan.id
        )
        _ = try store.addDayPhoto(photo)

        let afterLocation = try store.updateDayPhotoLocation(
            id: photo.id,
            coordinate: coord,
            locationName: "箱根湯本",
            placeTagID: nil
        )
        #expect(afterLocation.dayPhotos.first?.planID == plan.id)
        #expect(afterLocation.dayPhotos.first?.locationName == "箱根湯本")

        let afterExclude = try store.updateDayPhotoPlanAssignment(
            id: photo.id,
            planID: nil,
            excludedPlanIDs: [plan.id, plan.id]
        )
        #expect(afterExclude.dayPhotos.first?.planID == nil)
        #expect(afterExclude.dayPhotos.first?.excludedPlanIDs == [plan.id])

        _ = try store.updateDayPhotoPlanAssignment(id: photo.id, planID: plan.id, excludedPlanIDs: [])
        let afterDelete = try store.deletePlanEvent(id: plan.id)
        #expect(afterDelete.planEvents.isEmpty)
        #expect(afterDelete.deletedPlanEvents[plan.id] != nil)
        #expect(afterDelete.dayPhotos.first?.planID == nil)
        #expect(afterDelete.dayPhotos.first?.excludedPlanIDs.isEmpty == true)
    }

    @Test func journalMergerAndScopingHandlePlanEventsAndAssignments() {
        let base = Date(timeIntervalSinceReferenceDate: 2_000)
        let later = base.addingTimeInterval(10)
        let pairA = UUID()
        let pairB = UUID()

        let keepID = UUID()
        let deleteID = UUID()

        let local = JournalSnapshot(
            dayPhotos: [
                DayPhotoAttachment(id: UUID(), pairID: nil, dayKey: "2026-11-20", planID: keepID, createdAt: base, updatedAt: base)
            ],
            planEvents: [
                PairPlanEvent(id: keepID, pairID: pairA, title: "古いタイトル", startDayKey: "2026-11-20", endDayKey: "2026-11-21", createdAt: base, updatedAt: base),
                PairPlanEvent(id: deleteID, pairID: pairA, title: "削除予定", startDayKey: "2026-11-25", endDayKey: "2026-11-25", createdAt: base, updatedAt: base)
            ]
        )
        let remote = JournalSnapshot(
            planEvents: [
                PairPlanEvent(id: keepID, pairID: pairA, title: "新しいタイトル", startDayKey: "2026-11-20", endDayKey: "2026-11-22", createdAt: base, updatedAt: later),
                PairPlanEvent(id: UUID(), pairID: pairB, title: "他ペア", startDayKey: "2026-11-10", endDayKey: "2026-11-10", createdAt: base, updatedAt: later)
            ],
            deletedPlanEvents: [deleteID: later]
        )

        let merged = JournalMerger.merge(local: local, remote: remote)
        #expect(merged.planEvents.count == 2)
        #expect(merged.planEvents.first(where: { $0.id == keepID })?.title == "新しいタイトル")
        #expect(merged.deletedPlanEvents[deleteID] == later)

        let scopedA = merged.scoped(to: pairA)
        #expect(scopedA.planEvents.count == 1)
        #expect(scopedA.planEvents.first?.id == keepID)

        let stamped = scopedA.stampingUnscoped(with: pairA)
        #expect(stamped.dayPhotos.first?.pairID == pairA)
        #expect(stamped.dayPhotos.first?.planID == keepID)
    }

    @Test func albumResolverMatchesByRangeOverridesAndExclusions() {
        let pairID = UUID()
        let base = Date(timeIntervalSinceReferenceDate: 5_000)

        let trip = PairPlanEvent(
            pairID: pairID,
            title: "沖縄旅行",
            startDayKey: "2026-11-10",
            endDayKey: "2026-11-12",
            icon: .trip,
            createdAt: base,
            updatedAt: base
        )
        let dinner = PairPlanEvent(
            pairID: pairID,
            title: "初日ディナー",
            startDayKey: "2026-11-10",
            endDayKey: "2026-11-10",
            icon: .gourmet,
            createdAt: base,
            updatedAt: base
        )

        let autoPhoto = DayPhotoAttachment(pairID: pairID, dayKey: "2026-11-11", createdAt: base, updatedAt: base)
        let explicitOutsidePhoto = DayPhotoAttachment(pairID: pairID, dayKey: "2026-11-13", planID: trip.id, createdAt: base, updatedAt: base)
        let explicitDinnerOnly = DayPhotoAttachment(pairID: pairID, dayKey: "2026-11-10", planID: dinner.id, createdAt: base, updatedAt: base)
        let excludedPhoto = DayPhotoAttachment(pairID: pairID, dayKey: "2026-11-12", excludedPlanIDs: [trip.id], createdAt: base, updatedAt: base)
        let sharedDay10 = DayPhotoAttachment(pairID: pairID, dayKey: "2026-11-10", createdAt: base, updatedAt: base)

        let allPhotos = [autoPhoto, explicitOutsidePhoto, explicitDinnerOnly, excludedPhoto, sharedDay10]
        let tripMedia = PairPlanAlbumResolver.mediaAttachments(for: trip, in: allPhotos, pairID: pairID)
        #expect(Set(tripMedia.map(\.id)) == Set([sharedDay10.id, autoPhoto.id, explicitOutsidePhoto.id]))

        let dinnerMedia = PairPlanAlbumResolver.mediaAttachments(for: dinner, in: allPhotos, pairID: pairID)
        #expect(Set(dinnerMedia.map(\.id)) == Set([sharedDay10.id, explicitDinnerOnly.id]))

        #expect(PairPlanAlbumResolver.effectivePlan(for: sharedDay10, among: [trip, dinner])?.id == dinner.id)
        #expect(PairPlanAlbumResolver.effectivePlan(for: explicitOutsidePhoto, among: [trip, dinner])?.id == trip.id)
        #expect(PairPlanAlbumResolver.effectivePlan(for: excludedPhoto, among: [trip, dinner]) == nil)
    }

    @Test func concurrentPlanChecklistAndDetailsEditsMergeWithoutDataLossAndCommutatively() throws {
        let dirA = URL.temporaryDirectory.appendingPathComponent("PlanMergeA-\(UUID().uuidString)")
        let dirB = URL.temporaryDirectory.appendingPathComponent("PlanMergeB-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: dirA)
            try? FileManager.default.removeItem(at: dirB)
        }

        let storeA = JournalStore(directory: dirA)
        let storeB = JournalStore(directory: dirB)
        let pairID = UUID()

        let existingKeep = PairPlanChecklistItem(title: "新幹線チケット", isDone: false, kind: .packing)
        let existingDelete = PairPlanChecklistItem(title: "傘", isDone: false, kind: .packing)
        let basePlan = PairPlanEvent(
            pairID: pairID,
            title: "箱根旅行",
            startDayKey: "2026-12-01",
            endDayKey: "2026-12-02",
            icon: .trip,
            memo: "最初のメモ",
            checklist: [existingKeep, existingDelete],
            authorRole: .partnerA
        )

        let seeded = try storeA.upsertPlanEvent(basePlan)
        _ = try storeB.mergeRemote(seeded)

        // Partner A edits title/memo, deletes "傘", and adds a todo item
        let planA = try #require(try storeA.load().planEvents.first)
        let itemA = PairPlanChecklistItem(title: "大涌谷で黒たまご", isDone: false, kind: .todo)
        var checklistA = planA.checklist.filter { $0.id != existingDelete.id }
        checklistA.append(itemA)
        _ = try storeA.upsertPlanEvent(PairPlanEvent(
            id: planA.id,
            pairID: pairID,
            title: "箱根温泉旅行",
            startDayKey: planA.startDayKey,
            endDayKey: planA.endDayKey,
            icon: .stay,
            memo: "旅館チェックイン15時",
            checklist: checklistA,
            deletedChecklistItemIDs: planA.deletedChecklistItemIDs,
            detailsUpdatedAt: planA.detailsUpdatedAt,
            authorRole: planA.authorRole,
            createdAt: planA.createdAt,
            updatedAt: .now
        ))

        // Partner B concurrently checks off "新幹線チケット" and adds a packing item (without touching title/memo)
        let planB = try #require(try storeB.load().planEvents.first)
        let itemB = PairPlanChecklistItem(title: "モバイルバッテリー", isDone: false, kind: .packing)
        var checklistB = planB.checklist
        if let idx = checklistB.firstIndex(where: { $0.id == existingKeep.id }) {
            checklistB[idx].isDone = true
        }
        checklistB.append(itemB)
        _ = try storeB.upsertPlanEvent(PairPlanEvent(
            id: planB.id,
            pairID: pairID,
            title: planB.title,
            startDayKey: planB.startDayKey,
            endDayKey: planB.endDayKey,
            icon: planB.icon,
            memo: planB.memo,
            checklist: checklistB,
            deletedChecklistItemIDs: planB.deletedChecklistItemIDs,
            detailsUpdatedAt: planB.detailsUpdatedAt,
            authorRole: planB.authorRole,
            createdAt: planB.createdAt,
            updatedAt: Date().addingTimeInterval(2)
        ))

        let snapA = try storeA.load()
        let snapB = try storeB.load()
        let mergedAB = JournalMerger.merge(local: snapA, remote: snapB)
        let mergedBA = JournalMerger.merge(local: snapB, remote: snapA)
        #expect(mergedAB == mergedBA)

        let mergedPlan = try #require(mergedAB.planEvents.first)
        // Partner A's title/icon/memo edit survives even though Partner B's checklist edit had a later timestamp
        #expect(mergedPlan.title == "箱根温泉旅行")
        #expect(mergedPlan.icon == .stay)
        #expect(mergedPlan.memo == "旅館チェックイン15時")
        // Partner B's toggle survives, Partner A's deletion survives, and BOTH newly added items survive
        #expect(mergedPlan.checklist.first(where: { $0.id == existingKeep.id })?.isDone == true)
        #expect(!mergedPlan.checklist.contains(where: { $0.id == existingDelete.id }))
        #expect(mergedPlan.checklist.contains(where: { $0.id == itemA.id && $0.title == "大涌谷で黒たまご" }))
        #expect(mergedPlan.checklist.contains(where: { $0.id == itemB.id && $0.title == "モバイルバッテリー" }))
    }

    @Test func concurrentWishItemEditsMergeDetailsCompletionAndLinkedPhotosCommutatively() throws {
        let dirA = URL.temporaryDirectory.appendingPathComponent("WishMergeA-\(UUID().uuidString)")
        let dirB = URL.temporaryDirectory.appendingPathComponent("WishMergeB-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: dirA)
            try? FileManager.default.removeItem(at: dirB)
        }

        let storeA = JournalStore(directory: dirA)
        let storeB = JournalStore(directory: dirB)
        let pairID = UUID()
        let photoKeep = UUID()
        let photoRemove = UUID()
        let photoA = UUID()
        let photoB = UUID()

        let baseWish = PairWishItem(
            pairID: pairID,
            title: "夜の水族館",
            category: .outing,
            isCompleted: false,
            linkedPhotoIDs: [photoKeep, photoRemove],
            note: nil,
            authorRole: .partnerA
        )
        let seeded = try storeA.upsertWishItem(baseWish)
        _ = try storeB.mergeRemote(seeded)

        // Partner A updates note, unlinks photoRemove, links photoA
        let wishA = try #require(try storeA.load().wishItems.first)
        _ = try storeA.upsertWishItem(PairWishItem(
            id: wishA.id,
            pairID: pairID,
            title: wishA.title,
            category: wishA.category,
            isCompleted: wishA.isCompleted,
            completedDayKey: wishA.completedDayKey,
            linkedPhotoIDs: [photoKeep, photoA],
            note: "クラゲがきれいだった",
            authorRole: wishA.authorRole,
            createdAt: wishA.createdAt,
            updatedAt: .now
        ))

        // Partner B marks completed and links photoB later
        let wishB = try #require(try storeB.load().wishItems.first)
        _ = try storeB.upsertWishItem(PairWishItem(
            id: wishB.id,
            pairID: pairID,
            title: wishB.title,
            category: wishB.category,
            isCompleted: true,
            completedDayKey: "2026-11-26",
            linkedPhotoIDs: [photoKeep, photoRemove, photoB],
            note: wishB.note,
            authorRole: wishB.authorRole,
            createdAt: wishB.createdAt,
            updatedAt: Date().addingTimeInterval(2)
        ))

        let snapA = try storeA.load()
        let snapB = try storeB.load()
        let mergedAB = JournalMerger.merge(local: snapA, remote: snapB)
        let mergedBA = JournalMerger.merge(local: snapB, remote: snapA)
        #expect(mergedAB == mergedBA)

        let mergedWish = try #require(mergedAB.wishItems.first)
        #expect(mergedWish.isCompleted == true)
        #expect(mergedWish.completedDayKey == "2026-11-26")
        #expect(mergedWish.note == "クラゲがきれいだった")
        #expect(Set(mergedWish.linkedPhotoIDs) == Set([photoKeep, photoA, photoB]))
    }
}
