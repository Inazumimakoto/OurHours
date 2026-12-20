import Foundation
import OurHoursCore
import Testing

struct CyclePredictionTests {
    private let base = CalendarDateValue(year: 2024, month: 2, day: 28)
    private func day(_ offset: Int) -> CalendarDateValue { base.addingCycleDays(offset) }

    private func profile(_ records: [(Int, Int?)], pms: [Int] = []) -> CycleProfileData {
        var profile = CycleProfileData()
        profile.periods = records.map { start, duration in
            CyclePeriodRecord(startDate: day(start), endDate: duration.map { day(start + $0 - 1) })
        }
        for offset in pms { profile.togglePMS(on: day(offset)) }
        return profile
    }

    @Test func defaultsAndSixCyclesAcrossLeapDay() {
        let empty = CyclePredictor.forecast(CycleProfileData(), today: base)
        #expect(empty.expectedStart == nil && empty.predictedPeriods.isEmpty)
        let f = CyclePredictor.forecast(profile([(0, nil)]), today: base)
        #expect(f.cycleDays == 28 && f.periodDays == 5 && f.pmsLeadDays == 5)
        #expect(f.predictedPeriods == (1...6).map { day(28 * $0)...day(28 * $0 + 4) })
        #expect(f.predictedPMS == (1...6).map { day(28 * $0 - 5)...day(28 * $0 - 1) })
        #expect(day(1) == CalendarDateValue(year: 2024, month: 2, day: 29))
    }

    @Test func learnsFromSixLatestValidIntervalsAndDurations() {
        // First valid interval (21) and duration (2) fall out of the six-sample window.
        let input = profile([(0, 2), (21, 2), (49, 3), (77, 4), (105, 5),
                             (133, 6), (161, 7), (197, 8), (255, 11), (256, 1)].reversed())
        let f = CyclePredictor.forecast(input, today: day(256))
        #expect(f.cycleDays == 30) // (28 * 15 + 36 * 6) / 21
        #expect(f.periodDays == 6) // (3 + 8 + 15 + 24 + 35 + 48) / 21
        var sparse = profile([(0, 1), (20, 11), (66, nil)])
        sparse.defaultCycleLengthDays = 32
        sparse.defaultPeriodLengthDays = 7
        let fallback = CyclePredictor.forecast(sparse, today: day(66))
        #expect(fallback.cycleDays == 32 && fallback.periodDays == 7)
    }

    @Test func ongoingAndRetroactiveConfirmation() {
        var data = profile([(0, nil)])
        let f = CyclePredictor.forecast(data, today: day(9))
        #expect(f.ongoingStart == base)
        #expect(f.marks(on: day(4)) == [.period] && f.marks(on: day(5)).isEmpty)
        let stale = CyclePredictor.forecast(data, today: day(10))
        #expect(stale.ongoingStart == nil && data.periods.first?.endDate == nil)
        #expect(stale.predictedPeriods.first?.lowerBound == day(28))
        data.periods[0].endDate = day(6)
        let corrected = CyclePredictor.forecast(data, today: day(10))
        #expect(corrected.periodDays == 7 && corrected.marks(on: day(6)) == [.period])
    }

    @Test func delayedForecastMovesAsAWholeUntilNextStart() {
        var input = profile([(0, 5)])
        let f = CyclePredictor.forecast(input, today: day(32))
        #expect(f.delayedDays == 4 && f.expectedStart == day(28))
        #expect(f.marks(on: day(28)).isEmpty)
        #expect(f.predictedPeriods.map(\.lowerBound) == (0..<6).map { day(32 + 28 * $0) })
        #expect(f.predictedPMS.count == 6 && f.predictedPMS.dropFirst().allSatisfy { $0.lowerBound >= day(32) })
        #expect(f.marks(on: day(26)).isEmpty)
        input.periods.append(.init(startDate: day(32)))
        let reset = CyclePredictor.forecast(input, today: day(32))
        #expect(reset.delayedDays == 0 && reset.expectedStart == day(64))
        #expect(reset.marks(on: day(32)) == [.period])
    }

    @Test func learnsEarliestPMSMarkWithinWindowAndKeepsIsolatedManualDays() {
        var data = profile([(0, 4), (28, 4), (56, nil)], pms: [-11, -10, -2, 25, 28, 45, 90])
        let f = CyclePredictor.forecast(data, today: day(56))
        #expect(f.pmsLeadDays == 7) // (10 + 3) / 2, rounded
        #expect(f.predictedPMS.first == day(77)...day(83))
        #expect(f.marks(on: day(45)) == [.manualPMS])
        data.togglePMS(on: day(45))
        #expect(!data.pmsDays.contains(day(45)) && data.pmsDays == data.pmsDays.sorted())
    }

    @Test func rangeOverlapForIndependentRolesAndBoundaries() {
        let own = CyclePredictor.forecast(profile([(0, 5)], pms: [23]), today: day(6))
        let partner = CyclePredictor.forecast(profile([(3, 4)]), today: day(6))
        #expect(own.marks(in: day(3)...day(3)) == [.period])
        #expect(partner.marks(on: day(3)) == [.period])
        #expect(own.marks(in: day(5)...day(22)).isEmpty)
        #expect(own.marks(in: day(4)...day(28)) == CycleMark.allCases)
        #expect(partner.marks(in: day(27)...day(30)) == [.predictedPMS])
    }

    @Test func legacyDecodeRoleMergeAndWithdrawalDominateStaleReplicas() throws {
        let legacy = try JSONDecoder().decode(JournalSnapshot.self, from: Data("{}".utf8))
        #expect(legacy.roleCycles.isEmpty)
        let pair = UUID()
        let store = JournalStore(directory: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let shared = try store.setSharedCycle(role: .partnerA, pairID: pair, profile: profile([(0, 5)], pms: [22]))
        let both = try store.setSharedCycle(role: .partnerB, pairID: pair, profile: profile([(3, 4)]))
        let cleared = try store.setSharedCycle(role: .partnerA, pairID: pair, profile: nil)
        let merged = JournalMerger.merge(local: both, remote: cleared)
        #expect(merged == cleared && merged == JournalMerger.merge(local: cleared, remote: both))
        #expect(merged.roleCycles["B"] == both.roleCycles["B"])
        let slot = try #require(merged.roleCycles["A"])
        #expect(!slot.isSharingEnabled && slot.profile == nil)
        #expect(try #require(shared.roleCycles["A"]).updatedAt < slot.updatedAt)
        let json = String(decoding: try JSONEncoder().encode(slot), as: UTF8.self)
        #expect(!json.contains("periods") && !json.contains("pmsDays") && !json.contains("Length"))
        #expect(try store.load() == cleared)
        #expect(merged.scoped(to: UUID()).roleCycles.isEmpty)
        #expect(try store.prepareForPairTransition(from: pair, to: pair).roleCycles == merged.roleCycles)
        #expect(try store.prepareForPairTransition(from: pair, to: pair, resetCycleSharing: true).roleCycles.isEmpty)
        _ = try store.mergeRemote(merged)
        #expect(try store.prepareForPairTransition(from: pair, to: UUID()).roleCycles.isEmpty)
    }

    @Test func encryptedEnvelopesContainOnlySenderConsent() throws {
        let pair = UUID()
        let config = PairConfiguration(pairID: pair, sharedSecret: Data(repeating: 7, count: 32),
                                       localRole: .partnerA, keyEpoch: 1)
        let partner = profile([(3, 5)], pms: [18])
        let mine = profile([(0, 5)], pms: [6])
        for consent in [false, true] {
            var journal = JournalSnapshot(roleCycles: [
                "A": .init(pairID: pair, profile: consent ? mine : nil, updatedAt: .now),
                "B": .init(pairID: pair, profile: partner, updatedAt: .now)
            ])
            journal.retainCycleSlot(of: .partnerA, for: pair)
            let envelope = PartnerSyncEnvelope(pairID: pair, senderRole: .partnerA, bleSessions: [], journal: journal)
            let ciphertext = try PartnerPayloadCipher.encrypt(envelope, using: config)
            let received = try PartnerPayloadCipher.decrypt(ciphertext, using: config).journal
            #expect(received.roleCycles["B"] == nil)
            #expect(received.roleCycles["A"]?.profile?.pmsDays == (consent ? mine.pmsDays : nil))
            #expect(received.roleCycles["A"]?.profile?.periods.map(\.startDate) == (consent ? [base] : nil))
        }
    }

    @Test func equalTimestampTiesCommuteAndPreferWithdrawal() {
        let pair = UUID(), time = Date()
        func snapshot(_ profile: CycleProfileData?) -> JournalSnapshot {
            .init(roleCycles: ["A": .init(pairID: pair, profile: profile, updatedAt: time)])
        }
        let a = snapshot(profile([(0, nil)])), b = snapshot(profile([(2, 5)]))
        let withdrawn = snapshot(nil)
        #expect(JournalMerger.merge(local: a, remote: b) == JournalMerger.merge(local: b, remote: a))
        #expect(JournalMerger.merge(local: a, remote: withdrawn) == withdrawn)
        #expect(JournalMerger.merge(local: withdrawn, remote: a) == withdrawn)
    }

    @Test func offlinePartnerConvergesAfterWithdrawalAndStaleReplay() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let author = JournalStore(directory: root.appendingPathComponent("author"))
        let partner = JournalStore(directory: root.appendingPathComponent("partner"))
        let pair = UUID()
        let shared = try author.setSharedCycle(role: .partnerA, pairID: pair, profile: profile([(0, nil)]))
        _ = try partner.mergeRemote(shared)
        let withdrawal = try author.setSharedCycle(role: .partnerA, pairID: pair, profile: nil)
        func forecast() throws -> CycleForecastSnapshot? {
            try partner.load().roleCycles["A"]?.profile.map { CyclePredictor.forecast($0, today: base) }
        }
        #expect(try forecast()?.expectedStart == day(28))
        _ = try partner.mergeRemote(withdrawal)
        _ = try partner.mergeRemote(shared)
        #expect(try forecast() == nil)
        #expect(try partner.load().roleCycles["A"] == withdrawal.roleCycles["A"])
    }

    @Test func laterWithdrawalOverridesStaleConsentEvenAfterLocalEdits() {
        let pair = UUID(), decision = Date()
        let data = profile([(0, nil)])
        let remote = SyncedCycleData(pairID: pair, profile: nil, updatedAt: decision.addingTimeInterval(5))
        let edit = SyncedCycleData(pairID: pair, profile: data, updatedAt: decision.addingTimeInterval(10),
                                   consentUpdatedAt: decision)
        #expect(SyncedCycleData.preferred(edit, remote) == remote)
        #expect(SyncedCycleData.preferred(remote, edit) == remote)
        #expect(SyncedCycleData.outbound(pairID: pair, consentUpdatedAt: decision, profile: data,
                                         local: edit, remote: remote) == remote)
        let optIn = decision.addingTimeInterval(12)
        let newerOptIn = SyncedCycleData(pairID: pair, profile: data, updatedAt: optIn, consentUpdatedAt: optIn)
        #expect(SyncedCycleData.outbound(pairID: pair, consentUpdatedAt: optIn, profile: data,
                                         local: remote, remote: remote)?.profile == data)
        // A stale local OFF at `decision` must not overturn a later explicit opt-in on another device.
        #expect(SyncedCycleData.outbound(pairID: pair, consentUpdatedAt: decision, profile: nil,
                                         local: remote, remote: newerOptIn) == newerOptIn)
        // A returning ON device with older data must not overwrite a newer server profile.
        let olderProfile = profile([(0, 4)])
        let olderLocal = SyncedCycleData(pairID: pair, profile: olderProfile, updatedAt: decision, consentUpdatedAt: decision)
        let newerRemote = SyncedCycleData(pairID: pair, profile: data, updatedAt: optIn, consentUpdatedAt: decision)
        #expect(SyncedCycleData.outbound(pairID: pair, consentUpdatedAt: decision, profile: olderProfile,
                                         local: olderLocal, remote: newerRemote) == newerRemote)
        // A restored device that still carries a local shared journal slot without a private consent file withdraws safely.
        let restored = SyncedCycleData.outbound(pairID: pair, consentUpdatedAt: .distantPast,
                                                profile: nil, local: edit, remote: edit)
        #expect(restored?.isSharingEnabled == false)
        #expect((restored?.updatedAt ?? .distantPast) > edit.updatedAt)
    }

    @Test func zoneAndPublicSlotSelectionCommutesAndIsIdempotent() {
        let pair = UUID(), time = Date()
        let on = SyncedCycleData(pairID: pair, profile: profile([(0, 4)]), updatedAt: time)
        let off = SyncedCycleData(pairID: pair, profile: nil, updatedAt: time.addingTimeInterval(2))
        for (zone, legacy) in [(on, off), (off, on)] {
            func envelope(_ slot: SyncedCycleData?) -> PartnerSyncEnvelope {
                PartnerSyncEnvelope(pairID: pair, senderRole: .partnerA, updatedAt: time.addingTimeInterval(3),
                                    bleSessions: [], journal: JournalSnapshot(roleCycles: slot.map { ["A": $0] } ?? [:]))
            }
            #expect(SyncedCycleData.preferredSlot(in: envelope(zone), legacy: envelope(legacy),
                                                  sender: .partnerA, pairID: pair) == off)
            #expect(SyncedCycleData.preferredSlot(in: envelope(nil), legacy: envelope(on),
                                                  sender: .partnerA, pairID: pair) == nil)
            #expect(SyncedCycleData.preferredSlot(in: envelope(nil), legacy: envelope(on),
                                                  sender: .partnerA, pairID: pair, omissionClearsCache: false) == on)
            #expect(SyncedCycleData.preferred(zone, legacy) == off)
            #expect(SyncedCycleData.preferred(zone, zone) == zone)
            let a = JournalSnapshot(roleCycles: ["A": zone]), b = JournalSnapshot(roleCycles: ["A": legacy])
            #expect(JournalMerger.merge(local: a, remote: b).roleCycles["A"] == off)
            #expect(JournalMerger.merge(local: a, remote: a) == a)
        }
    }

    @Test func provisionalAndOverlappingMarks() {
        let f = CyclePredictor.forecast(profile([(0, nil)], pms: [1]), today: day(1))
        #expect(f.marks(on: base) == [.period])
        #expect(f.marks(on: day(1)) == [.period, .manualPMS])
        #expect(f.marks(on: day(2)) == [.predictedPeriod])
        #expect(f.marks(on: day(4)) == [.predictedPeriod])
        #expect(f.marks(on: day(5)).isEmpty)
        #expect(f.marks(in: day(1)...day(28)) == CycleMark.allCases)
    }

    @Test func editsAndDecodeNormalizePeriodHistory() throws {
        var data = profile([(5, -2), (0, 12), (0, 10), (60, nil)])
        data = try JSONDecoder().decode(CycleProfileData.self, from: JSONEncoder().encode(data))
        #expect(data.periods.map(\.startDate) == [base, day(5), day(60)])
        #expect(data.periods[1].endDate == day(5))
        #expect(data.periods[2].endDate == nil)
        #expect(data.normalized(through: day(10)).periods.map(\.endDate) == [day(4), day(5)])
        data.startPeriod(on: day(3))
        data.startPeriod(on: day(3))
        #expect(data.periods.map(\.startDate) == [base, day(3), day(5), day(60)])
        #expect(data.periods[0].endDate == day(2))
        let id = data.periods[2].id
        data.setPeriodEnd(id: id, endDate: nil)
        let f = CyclePredictor.forecast(data, today: day(6))
        #expect(f.ongoingStart == day(5) && f.expectedStart == day(33))
        data.deletePeriod(id: id)
        #expect(!data.periods.contains { $0.id == id })
    }

    @Test func futureStartDoesNotShortenHistoricalPeriod() throws {
        let raw = profile([(0, 8), (3, nil)])
        let decoded = try JSONDecoder().decode(CycleProfileData.self, from: JSONEncoder().encode(raw))
        let f = CyclePredictor.forecast(decoded, today: day(1))
        #expect(f.periodDays == 8)
        #expect(f.marks(on: day(6)) == [.period])
    }
}
