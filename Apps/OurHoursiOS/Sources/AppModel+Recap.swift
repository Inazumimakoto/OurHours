import Foundation
import OurHoursCore

extension AppModel {
    var recapMemos: [String: String] {
        let days = Set(journal.dailyMemos.keys).union(journal.roleDailyMemos.values.map(\.dayKey))
        return days.reduce(into: [:]) { result, day in
            result[day] = memo(forDayKey: day)?.text
        }
    }

    var recapDataKey: RecapDataKey {
        RecapDataKey(
            journal: journal, pairID: snapshot.pairConfiguration?.pairID,
            role: snapshot.pairConfiguration?.localRole, sessions: snapshot.sessions,
            peerSessions: peerSessions, locationSessions: locationMatchedSessions
        )
    }

    private var recapInputs: RecapReportInputs {
        recapDataKey.inputs(memos: recapMemos)
    }

    var availableRecapPeriods: [CoupleRecapPeriod] {
        recapInputs.periods(asOf: .now)
    }

    func buildRecapReport(for period: CoupleRecapPeriod, now: Date = .now) -> CoupleRecapReport {
        recapInputs.report(for: period, regions: mapRegionResolver.cache, now: now)
    }

    func homeArrivalRecapPeriod(dismissedIDs: Set<String>, now: Date = .now) -> CoupleRecapPeriod? {
        guard let period = CoupleRecapAggregator.homeArrivalPeriod(now: now, availablePeriods: recapInputs.periods(asOf: now)),
              !dismissedIDs.contains(period.id) else { return nil }
        return period
    }

    func recapMonth(for date: Date) -> CoupleRecapPeriod {
        let value = CalendarDateValue(date: date)
        return .month(year: value.year, month: value.month)
    }

    func memoryMapPins(for period: CoupleRecapPeriod) -> [MemoryMapPin] {
        memoryMapPins.filter { period.contains(dayKey: $0.dayKey) }
    }
}

// Compare the inputs to resolvedEncounters instead of resolving the entire history to detect changes.
struct RecapDataKey: Equatable, Sendable {
    let journal: JournalSnapshot
    let pairID: UUID?
    let role: PeerRole?
    let sessions: [EncounterSession]
    let peerSessions: [SyncedPeerSession]
    let locationSessions: [LocationMatchedSession]

    func inputs(memos: [String: String]) -> RecapReportInputs {
        func includes(_ owner: UUID?) -> Bool { pairID == nil || owner == nil || owner == pairID }

        let encounters = EncounterCalendarAggregator.resolveEncounters(
            autoSessions: sessions, peerSessions: peerSessions.filter { $0.pairID == pairID },
            locationSessions: locationSessions, journal: journal
        )
        // The aggregator orders photos, plans and wishes when it constructs the report.
        return RecapReportInputs(
            encounters: encounters,
            places: Dictionary(grouping: journal.dayPlaceTags.filter { includes($0.pairID) }, by: \.dayKey),
            media: Dictionary(grouping: journal.dayPhotos.filter { includes($0.pairID) }, by: \.dayKey),
            memos: memos, plans: journal.planEvents.filter { includes($0.pairID) },
            wishes: journal.wishItems.filter { includes($0.pairID) }
        )
    }
}

struct RecapReportInputs: Sendable {
    let encounters: [ResolvedEncounter]
    let places: [String: [DayPlaceTag]]
    let media: [String: [DayPhotoAttachment]]
    let memos: [String: String]
    let plans: [PairPlanEvent]
    let wishes: [PairWishItem]

    func periods(asOf now: Date) -> [CoupleRecapPeriod] {
        CoupleRecapAggregator.availablePeriods(
            encounters: encounters, placeTagsByDay: places, mediaByDay: media,
            memosByDay: memos, plans: plans, wishes: wishes, now: now
        )
    }

    func report(for period: CoupleRecapPeriod, regions: [String: ResolvedPinRegion], now: Date) -> CoupleRecapReport {
        CoupleRecapAggregator.buildReport(
            period: period, encounters: encounters, placeTagsByDay: places, mediaByDay: media,
            memosByDay: memos, plans: plans, wishes: wishes, resolvedRegions: regions, now: now
        )
    }
}
