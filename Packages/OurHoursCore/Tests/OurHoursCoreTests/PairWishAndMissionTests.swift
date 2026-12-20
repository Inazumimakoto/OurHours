import Foundation
import Testing
@testable import OurHoursCore

struct PairWishAndMissionTests {
    @Test func wishItemRoundTripsAndDeduplicatesPhotoIDs() throws {
        let p1 = UUID()
        let p2 = UUID()
        let pairID = UUID()
        let wish = PairWishItem(
            pairID: pairID,
            title: "夜景を見に行く",
            category: .outing,
            isCompleted: true,
            completedDayKey: "2026-10-15",
            linkedPhotoIDs: [p1, p2, p1],
            note: "きれいだった",
            authorRole: .partnerA
        )
        #expect(wish.linkedPhotoIDs == [p1, p2])

        let data = try JSONEncoder().encode(wish)
        let decoded = try JSONDecoder().decode(PairWishItem.self, from: data)
        #expect(decoded == wish)
    }

    @Test func legacyJournalSnapshotDecodesWithoutWishItems() throws {
        let legacyJSON = """
        {
          "manualRecords": [],
          "sessionOverrides": [],
          "dailyMemos": {},
          "deletedManualRecords": [],
          "roleProfiles": {},
          "deletedSessionOverrides": [],
          "deletedMemoDays": {}
        }
        """
        let snapshot = try JSONDecoder().decode(JournalSnapshot.self, from: Data(legacyJSON.utf8))
        #expect(snapshot.wishItems.isEmpty)
        #expect(snapshot.deletedWishItems.isEmpty)
    }

    @Test func journalStoreWishCRUDScrubsDeletedPhotoAndMergesWithTombstones() throws {
        let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = JournalStore(directory: dir)
        let pairID = UUID()
        let otherPairID = UUID()
        let photoA = UUID()
        let photoB = UUID()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        try store.addDayPhoto(DayPhotoAttachment(id: photoA, pairID: pairID, dayKey: "2026-10-15", createdAt: t0, updatedAt: t0))
        try store.addDayPhoto(DayPhotoAttachment(id: photoB, pairID: pairID, dayKey: "2026-10-16", createdAt: t0, updatedAt: t0))

        let wish = PairWishItem(
            pairID: pairID,
            title: "  観覧車に乗る  ",
            category: .outing,
            isCompleted: true,
            completedDayKey: "2026-10-15",
            linkedPhotoIDs: [photoA, photoB],
            note: "  最高！ ",
            createdAt: t0,
            updatedAt: t0
        )
        let unscopedWish = PairWishItem(title: "未ペア願望", createdAt: t0, updatedAt: t0)
        let otherPairWish = PairWishItem(pairID: otherPairID, title: "別ペア", createdAt: t0, updatedAt: t0)

        try store.upsertWishItem(wish)
        try store.upsertWishItem(unscopedWish)
        try store.upsertWishItem(otherPairWish)

        var snap = try store.load()
        #expect(snap.wishItems.first(where: { $0.id == wish.id })?.title == "観覧車に乗る")
        #expect(snap.wishItems.first(where: { $0.id == wish.id })?.note == "最高！")

        // Deleting photoA removes photoA from wish.linkedPhotoIDs automatically.
        snap = try store.deleteDayPhoto(id: photoA)
        let afterPhotoDelete = try #require(snap.wishItems.first(where: { $0.id == wish.id }))
        #expect(afterPhotoDelete.linkedPhotoIDs == [photoB])

        let scoped = snap.scoped(to: pairID)
        #expect(scoped.wishItems.contains { $0.id == wish.id })
        #expect(scoped.wishItems.contains { $0.id == unscopedWish.id })
        #expect(!scoped.wishItems.contains { $0.id == otherPairWish.id })

        let stamped = scoped.stampingUnscoped(with: pairID)
        #expect(stamped.wishItems.first(where: { $0.id == unscopedWish.id })?.pairID == pairID)

        // Merge with remote deletion tombstone
        let deleteStoreDir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: deleteStoreDir) }
        var remoteSnap = snap
        remoteSnap.wishItems.removeAll { $0.id == unscopedWish.id }
        remoteSnap.deletedWishItems[unscopedWish.id] = Date().addingTimeInterval(10)

        let merged = JournalMerger.merge(local: snap, remote: remoteSnap)
        #expect(!merged.wishItems.contains { $0.id == unscopedWish.id })
        #expect(merged.deletedWishItems[unscopedWish.id] != nil)
    }

    @Test func missionEvaluatorCalculatesConsecutiveDaysOvernightWishesAndMapCounts() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let d1 = cal.date(from: DateComponents(year: 2026, month: 8, day: 10, hour: 18))!
        let d2End = cal.date(from: DateComponents(year: 2026, month: 8, day: 11, hour: 20))! // 26h, overnight across 10 & 11
        let d3 = cal.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 10))!
        let d3End = cal.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 14))! // 4h on day 12

        let enc1 = ResolvedEncounter(id: UUID(), source: .auto(sessionID: UUID()), startedAt: d1, endedAt: d2End, status: .completed, connectionPath: .scanDiscovery)
        let enc2 = ResolvedEncounter(id: UUID(), source: .manual(recordID: UUID()), startedAt: d3, endedAt: d3End, status: .completed, connectionPath: nil)
        let pairID = UUID()

        let photo1 = DayPhotoAttachment(id: UUID(), pairID: pairID, dayKey: "2026-08-10", authorRole: .partnerA)
        let photo2 = DayPhotoAttachment(id: UUID(), pairID: pairID, dayKey: "2026-08-10", authorRole: .partnerB)
        let wishDoneWithPhoto = PairWishItem(pairID: pairID, title: "花火", isCompleted: true, completedDayKey: "2026-08-10", linkedPhotoIDs: [photo1.id])
        let wishDoneWithoutPhoto = PairWishItem(pairID: pairID, title: "カフェ", isCompleted: true, completedDayKey: "2026-08-11")
        let plan = PairPlanEvent(pairID: pairID, title: "夏休み旅行", startDayKey: "2026-08-10", endDayKey: "2026-08-12")

        let journal = JournalSnapshot(
            dailyMemos: ["2026-08-10": DailyMemo(dayKey: "2026-08-10", text: "楽しかった", updatedAt: d1, pairID: pairID)],
            dayPhotos: [photo1, photo2],
            planEvents: [plan],
            wishItems: [wishDoneWithPhoto, wishDoneWithoutPhoto]
        )

        let input = PairMissionEvaluator.buildInput(
            resolvedEncounters: [enc1, enc2],
            journal: journal,
            pairID: pairID,
            mapPinCount: 4,
            visitedPrefectureCount: 3,
            visitedCountryCount: 2,
            calendar: cal,
            now: d3End
        )
        #expect(input.metDays == 3)
        #expect(input.cumulativeHours == 30)
        #expect(input.overnightCount == 1)
        #expect(input.longestSessionHours == 26)
        #expect(input.maxConsecutiveMetDays == 3)
        #expect(input.photoCount == 2)
        #expect(input.bothAuthoredPhotoDays == 1)
        #expect(input.memoDays == 1)
        #expect(input.mapPinCount == 4)
        #expect(input.planCount == 1)
        #expect(input.visitedPrefectures == 3)
        #expect(input.visitedCountries == 2)
        #expect(input.completedWishCount == 2)
        #expect(input.photoLinkedWishCount == 1)

        let results = PairMissionEvaluator.evaluate(input: input)
        let byID = Dictionary(uniqueKeysWithValues: results.map { ($0.id, $0) })
        #expect(byID["time.streak3"]?.isCompleted == true)
        #expect(byID["time.overnight1"]?.isCompleted == true)
        #expect(byID["time.hours24"]?.isCompleted == true)
        #expect(byID["memories.bothPhotos"]?.isCompleted == true)
        #expect(byID["travel.pref3"]?.isCompleted == true)
        #expect(byID["travel.world2"]?.isCompleted == true)
        #expect(byID["wishes.done1"]?.isCompleted == true)
        #expect(byID["wishes.done10"]?.isCompleted == false)
    }

    @Test func homeDecorCatalogAndMissionRewardsCoverAllDefinitionsAndRoundTrip() throws {
        let missionIDs = Set(PairMissionCatalog.all.map(\.id))
        let allItems = HomeDecorCatalog.allItems
        #expect(Set(allItems.map(\.id)).count == allItems.count)

        #expect(Set(allItems.compactMap { item -> HomeAuraDecor? in
            if case let .aura(value) = item.payload { return value }
            return nil
        }) == Set(HomeAuraDecor.allCases))
        #expect(Set(allItems.compactMap { item -> HomeSkyMotifDecor? in
            if case let .skyMotif(value) = item.payload { return value }
            return nil
        }) == Set(HomeSkyMotifDecor.allCases))
        #expect(Set(allItems.compactMap { item -> HomeParticleDecor? in
            if case let .particle(value) = item.payload { return value }
            return nil
        }) == Set(HomeParticleDecor.allCases))

        let milestoneBadges = Set(allItems.compactMap { item -> HomeMilestoneRank? in
            if case let .titleBadge(.milestone(rank)) = item.payload { return rank }
            return nil
        })
        #expect(milestoneBadges == Set(HomeMilestoneRank.allCases))

        let missionBadges = Set(allItems.compactMap { item -> String? in
            if case let .titleBadge(.mission(id)) = item.payload { return id }
            return nil
        })
        #expect(missionBadges == missionIDs)

        for item in allItems {
            if case let .mission(reqID) = item.requirement {
                #expect(missionIDs.contains(reqID))
            }
        }
        for item in BubbleUnlockCatalog.allItems {
            if case let .mission(reqID) = item.requirement {
                #expect(missionIDs.contains(reqID))
            }
        }

        // Combined 4-slot loadout persists and decodes safely even with unknown raw values
        let loadout = HomeDecorLoadout(
            aura: .moonlitGlow,
            skyMotif: .hotAirBalloon,
            particle: .twinkleStars,
            titleBadge: .mission("travel.pref3")
        )
        #expect(!loadout.isEmpty)
        #expect(loadout.activeSlotCount == 4)
        let data = try JSONEncoder().encode(loadout)
        let decoded = try JSONDecoder().decode(HomeDecorLoadout.self, from: data)
        #expect(decoded == loadout)

        let corruptedJSON = """
        {
          "aura": "futureAura",
          "skyMotif": "pastelGarland",
          "particle": "futureParticles",
          "titleBadge": "mission:nonexistent.mission"
        }
        """
        let fallback = try JSONDecoder().decode(HomeDecorLoadout.self, from: Data(corruptedJSON.utf8))
        #expect(fallback.aura == .none)
        #expect(fallback.skyMotif == .pastelGarland)
        #expect(fallback.particle == .none)
        #expect(fallback.titleBadge == .none)

        // Unlock evaluation for specific missions & milestone thresholds
        let threeCompleted = Set(["time.met1", "time.overnight1", "wishes.done1"])
        let progress3 = HomeDecorUnlockProgress(
            completedMissionIDs: threeCompleted,
            missionFractions: ["time.met10": 0.4]
        )
        #expect(progress3.isUnlocked(.mission("time.overnight1")))
        #expect(progress3.isUnlocked(.completedMissionCount(3)))
        #expect(!progress3.isUnlocked(.completedMissionCount(8)))
        #expect(progress3.currentMilestoneRank == .spark)
        #expect(progress3.nextMilestoneRank == .harmony)
        #expect(progress3.progressFraction(for: .mission("time.met10")) == 0.4)

        let overnightRewards = MissionRewardCatalog.rewards(forMissionID: "time.overnight1")
        #expect(overnightRewards.contains { $0.title == "ナイトキャップ" })
        #expect(overnightRewards.contains { $0.title == "月あかりオーラ" })
        #expect(overnightRewards.contains { $0.kind == .titleBadge })

        #expect(!progress3.isUnlocked(.plus))
        #expect(!progress3.unlockedItemIDs.contains("home.aura.celestialHalo"))
        #expect(!progress3.unlockedItemIDs.contains("home.sky.shootingStarArc"))
        #expect(!progress3.unlockedItemIDs.contains("home.particle.diamondSparkles"))

        let plusProgress = HomeDecorUnlockProgress(hasPlus: true)
        #expect(plusProgress.isUnlocked(.plus))
        #expect(plusProgress.unlockedItemIDs.contains("home.aura.celestialHalo"))
        #expect(plusProgress.unlockedItemIDs.contains("home.sky.shootingStarArc"))
        #expect(plusProgress.unlockedItemIDs.contains("home.particle.diamondSparkles"))
    }

    @Test func reviewPromptPolicyEnforcesEngagementCooldownAndLifetimeCap() {
        let baseDate = Date(timeIntervalSinceReferenceDate: 100_000_000)
        var state = ReviewPromptState()

        #expect(!ReviewPromptPolicy.shouldRequestReview(
            state: state,
            currentVersion: "1.2.1",
            completedMissionCount: 1,
            metDayCount: 2,
            completedWishCount: 0,
            now: baseDate
        ))

        #expect(ReviewPromptPolicy.shouldRequestReview(
            state: state,
            currentVersion: "1.2.1",
            completedMissionCount: 0,
            metDayCount: 3,
            completedWishCount: 0,
            now: baseDate
        ))
        #expect(ReviewPromptPolicy.shouldRequestReview(
            state: state,
            currentVersion: "1.2.1",
            completedMissionCount: 2,
            metDayCount: 0,
            completedWishCount: 0,
            now: baseDate
        ))
        #expect(ReviewPromptPolicy.shouldRequestReview(
            state: state,
            currentVersion: "1.2.1",
            completedMissionCount: 0,
            metDayCount: 0,
            completedWishCount: 1,
            now: baseDate
        ))

        state = ReviewPromptPolicy.recordingPrompt(from: state, version: "1.2.1", at: baseDate)
        #expect(state.promptCount == 1)

        // Same version blocked even much later
        #expect(!ReviewPromptPolicy.shouldRequestReview(
            state: state,
            currentVersion: "1.2.1",
            completedMissionCount: 5,
            metDayCount: 10,
            completedWishCount: 2,
            now: baseDate.addingTimeInterval(120 * 86_400)
        ))

        // Newer version within 90 days still blocked
        #expect(!ReviewPromptPolicy.shouldRequestReview(
            state: state,
            currentVersion: "1.2.2",
            completedMissionCount: 5,
            metDayCount: 10,
            completedWishCount: 2,
            now: baseDate.addingTimeInterval(89 * 86_400)
        ))

        // Newer version at >=90 days allowed
        let day90 = baseDate.addingTimeInterval(90 * 86_400)
        #expect(ReviewPromptPolicy.shouldRequestReview(
            state: state,
            currentVersion: "1.2.2",
            completedMissionCount: 5,
            metDayCount: 10,
            completedWishCount: 2,
            now: day90
        ))

        // Lifetime cap at 3
        state = ReviewPromptPolicy.recordingPrompt(from: state, version: "1.2.2", at: day90)
        let day200 = baseDate.addingTimeInterval(200 * 86_400)
        state = ReviewPromptPolicy.recordingPrompt(from: state, version: "1.3.0", at: day200)
        #expect(state.promptCount == 3)
        #expect(!ReviewPromptPolicy.shouldRequestReview(
            state: state,
            currentVersion: "1.4.0",
            completedMissionCount: 10,
            metDayCount: 50,
            completedWishCount: 5,
            now: baseDate.addingTimeInterval(400 * 86_400)
        ))
    }
}
