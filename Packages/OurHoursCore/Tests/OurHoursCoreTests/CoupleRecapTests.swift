import Foundation
import OurHoursCore
import Testing

struct CoupleRecapTests {
    private let october = CoupleRecapPeriod.month(year: 2026, month: 10)
    private var tokyo: Calendar {
        var civil = Calendar(identifier: .gregorian)
        civil.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return civil
    }

    private func date(_ value: String) -> Date { try! Date(value, strategy: .iso8601) }

    private func encounter(_ start: String, _ end: String?, status: SessionStatus = .completed) -> ResolvedEncounter {
        let id = UUID()
        return ResolvedEncounter(id: id, source: .auto(sessionID: id), startedAt: date(start), endedAt: end.map(date),
                                 status: status, connectionPath: nil)
    }

    private func report(
        _ period: CoupleRecapPeriod, _ encounters: [ResolvedEncounter] = [], tags: [DayPlaceTag] = [],
        media: [DayPhotoAttachment] = [], memos: [String: String] = [:], plans: [PairPlanEvent] = [],
        wishes: [PairWishItem] = [], regions: [String: ResolvedPinRegion] = [:], calendar: Calendar? = nil
    ) -> CoupleRecapReport {
        CoupleRecapAggregator.buildReport(
            period: period, encounters: encounters, placeTagsByDay: Dictionary(grouping: tags, by: \.dayKey),
            mediaByDay: Dictionary(grouping: media, by: \.dayKey), memosByDay: memos, plans: plans, wishes: wishes,
            resolvedRegions: regions, now: date("2026-11-02T03:00:00Z"), calendar: calendar ?? tokyo
        )
    }

    @Test func periodLabelsAndCivilDayValidation() {
        #expect(october.id == "month:2026-10")
        #expect(october.title == "2026年10月")
        #expect(october.subtitle == "10月のふたりレポート")
        #expect(october.contains(dayKey: "2026-10-31"))
        #expect(!october.contains(dayKey: "2026-10-32"))
        let leap = CoupleRecapPeriod.year(year: 2024)
        #expect(leap.contains(dayKey: "2024-02-29"))
        #expect(!leap.contains(dayKey: "2024-02-30"))
        #expect(report(leap).totalDaysInPeriod == 366)
        #expect(!report(leap).hasAnyData)
    }

    @Test func monthlyAndYearlyReportsClipUnionAndDistributeTime() throws {
        let sessions = [
            encounter("2026-09-30T23:00:00+09:00", "2026-10-01T07:00:00+09:00"),
            encounter("2026-10-01T05:00:00+09:00", "2026-10-01T13:00:00+09:00"),
            encounter("2026-10-31T23:00:00+09:00", "2026-11-01T00:00:00+09:00")
        ]
        let month = report(october, sessions)
        #expect(month.totalDaysInPeriod == 31 && month.metDays == 2)
        #expect(month.totalSeconds == 14 * 3600)
        #expect(month.cumulativeSeconds == 15 * 3600)
        #expect(month.encounterCount == 3)
        #expect(month.longestSessionSeconds == 8 * 3600)
        #expect(month.averageSessionSeconds == 16 * 3600 / 3)
        #expect(month.timeOfDayDistribution.map(\.totalSeconds) == [21600, 3600, 3600, 21600])
        #expect(month.weekdayDistribution.map(\.metDays) == [0, 0, 0, 0, 1, 0, 1])
        #expect(month.weekdayDistribution[4].totalSeconds == 13 * 3600)
        #expect(month.longestDay?.dayKey == "2026-10-01")
        #expect(month.monthlyBreakdown.isEmpty)
        let annual = report(.year(year: 2026), sessions)
        #expect(annual.totalSeconds == 15 * 3600 && annual.metDays == 3)
        #expect(annual.cumulativeSeconds == 15 * 3600)
        #expect(annual.monthlyBreakdown.count == 12)
        #expect(annual.monthlyBreakdown[8].totalSeconds == 3600)
        #expect(annual.monthlyBreakdown[9].totalSeconds == month.totalSeconds)
        #expect(annual.monthlyBreakdown[10].metDays == 0)
        #expect(annual == report(.year(year: 2026), sessions.reversed()))
        #expect(try JSONDecoder().decode(CoupleRecapReport.self, from: JSONEncoder().encode(annual)) == annual)
    }

    @Test func repeatedHourAndUnknownEnds() {
        var newYork = tokyo
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        let sessions = [
            encounter("2026-11-01T00:30:00-04:00", "2026-11-01T06:30:00-05:00"),
            encounter("2026-11-02T12:00:00-05:00", nil, status: .unknownEnd)
        ]
        let result = report(.month(year: 2026, month: 11), sessions, calendar: newYork)
        #expect(result.metDays == 2 && result.encounterCount == 2)
        #expect(result.totalSeconds == 7 * 3600)
        #expect(result.timeOfDayDistribution.last?.totalSeconds == 6.5 * 3600)
        #expect(result.averageSessionSeconds == result.totalSeconds)
    }

    @Test func tagsLinkedPhotosAndEXIFBuildRecurringPlaces() throws {
        let park = GeoCoordinate(latitude: 35.68, longitude: 139.77)
        let cafe = GeoCoordinate(latitude: 35.69, longitude: 139.77)
        let tag = DayPlaceTag(dayKey: "2026-10-01", name: "公園", coordinate: park)
        let linked = DayPhotoAttachment(dayKey: tag.dayKey, placeTagID: tag.id)
        let otherDay = DayPhotoAttachment(dayKey: "2026-10-02", coordinate: .init(latitude: 35.6809, longitude: 139.77))
        let cafePhoto = DayPhotoAttachment(dayKey: tag.dayKey, coordinate: cafe, locationName: "カフェ")
        let video = DayPhotoAttachment(dayKey: tag.dayKey, mediaKind: .video, placeTagID: tag.id)
        let photos = [linked, otherDay, cafePhoto, video]
        let sessions = [encounter("2026-10-01T12:00:00+09:00", "2026-10-01T14:00:00+09:00")]
        let result = report(october, sessions, tags: [tag], media: photos, memos: [tag.dayKey: " お散歩 ", "2026-10-03": " "],
                            regions: [MapRegionCatalog.coordinateCacheKey(for: park): .init(countryCode: "JP", countryName: "日本", prefectureCode: "13")])
        let spot = try #require(result.topPlaces.first)
        #expect(result.allPlaces.count == 2)
        #expect(spot.title == "公園" && spot.subtitle == "東京都" && spot.latitude == park.latitude)
        #expect(spot.visitedDayKeys == ["2026-10-01", "2026-10-02"] && spot.visitCount == 2)
        #expect(spot.photoCount == 2 && spot.totalSeconds == 3600)
        #expect(result.allPlaces.first { $0.title == "カフェ" }?.totalSeconds == 3600)
        #expect(result.photoCount == 3 && result.videoCount == 1 && result.memoCount == 1)
        #expect(result.longestDay?.memoPreview == "お散歩" && result.longestDay?.placeLabel == "公園")
        #expect(result.featuredPhotoIDs.contains(otherDay.id) && !result.featuredPhotoIDs.contains(video.id))
        #expect(result.dayHighlights.count == 2 && result.metDays == 1)
    }

    @Test func completionsAndAvailablePeriodsUseTheCompletionDay() {
        let plans = [
            PairPlanEvent(title: "旅行", startDayKey: "2026-09-30", endDayKey: "2026-10-02"),
            PairPlanEvent(title: "進行中", startDayKey: "2026-10-31", endDayKey: "2026-11-02"),
            PairPlanEvent(title: "予定", startDayKey: "2027-02-01")
        ]
        let wishes = [
            PairWishItem(title: "登山", isCompleted: true, completedDayKey: "2026-10-01"),
            PairWishItem(title: "未完", completedDayKey: "2026-10-01"),
            PairWishItem(title: "去年", isCompleted: true, completedDayKey: "2025-12-01")
        ]
        let month = report(october, plans: plans, wishes: wishes)
        #expect(month.hasAnyData && month.completedWishTitles == ["登山"] && month.planTitles == ["旅行"])
        #expect(month.completedPlanCount == 1 && month.completedWishCount == 1)
        let periods = CoupleRecapAggregator.availablePeriods(
            encounters: [encounter("2026-08-31T23:30:00+09:00", "2026-09-01T00:30:00+09:00")],
            placeTagsByDay: [:], mediaByDay: [:], memosByDay: ["2026-04-01": "桜", "2026-03-01": "  "],
            plans: plans, wishes: wishes, now: date("2026-11-02T03:00:00Z"), calendar: tokyo
        )
        #expect(periods.map(\.id) == ["year:2026", "month:2026-11", "month:2026-10", "month:2026-09",
                                     "month:2026-08", "month:2026-04", "year:2025", "month:2025-12"])
        #expect(CoupleRecapAggregator.availablePeriods(encounters: [], placeTagsByDay: [:], mediaByDay: [:],
                                                       memosByDay: [:], plans: [], wishes: []).isEmpty)
    }

    @Test func arrivalWindowsRespectLocalDayAndYearPriority() {
        let year = CoupleRecapPeriod.year(year: 2025)
        let december = CoupleRecapPeriod.month(year: 2025, month: 12)
        func arrival(_ instant: String, _ periods: [CoupleRecapPeriod]) -> CoupleRecapPeriod? {
            CoupleRecapAggregator.homeArrivalPeriod(now: date(instant), availablePeriods: periods, calendar: tokyo)
        }
        #expect(arrival("2025-12-31T15:00:00Z", [december, year]) == year)
        #expect(arrival("2026-01-14T14:59:59Z", [year]) == year)
        #expect(arrival("2026-01-14T15:00:00Z", [year]) == nil)
        #expect(arrival("2026-01-10T09:00:00Z", [december]) == december)
        #expect(arrival("2026-01-11T09:00:00Z", [december]) == nil)
        #expect(arrival("2026-11-10T14:59:59Z", [october]) == october)
        #expect(arrival("2026-11-10T15:00:00Z", [october]) == nil)
        #expect(arrival("2026-11-02T03:00:00Z", [year]) == nil)
    }
}
