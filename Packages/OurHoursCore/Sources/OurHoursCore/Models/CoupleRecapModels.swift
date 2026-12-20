import Foundation
import OurHoursWidgetShared

public enum CoupleRecapPeriod: Hashable, Codable, Sendable, Identifiable {
    case month(year: Int, month: Int)
    case year(year: Int)

    fileprivate var yearNumber: Int {
        switch self {
        case let .month(year, _), let .year(year): year
        }
    }

    // Annual summaries precede the individual months of the same year.
    fileprivate var sortMonth: Int {
        if case let .month(_, month) = self { return month }
        return 13
    }

    public var id: String {
        switch self {
        case .month: "month:" + dayKeyPrefix.dropLast()
        case .year: "year:" + dayKeyPrefix.dropLast()
        }
    }

    public var title: String {
        switch self {
        case let .month(year, month): "\(year)年\(month)月"
        case let .year(year): "\(year)年"
        }
    }

    public var subtitle: String { coreText("\(shortLabel)のふたりレポート", "\(shortLabel)的兩人回顧") }

    public var shortLabel: String {
        if case let .month(_, month) = self { return "\(month)月" }
        return title
    }

    public var dayKeyPrefix: String {
        switch self {
        case let .month(year, month): String(format: "%04d-%02d-", year, month)
        case let .year(year): String(format: "%04d-", year)
        }
    }

    public func contains(dayKey: String) -> Bool {
        dayKey.hasPrefix(dayKeyPrefix) && Self.parse(dayKey) != nil
    }

    fileprivate static func parse(_ key: String) -> CalendarDateValue? {
        guard key.utf8.count == 10, let value = PairPlanEvent.calendarDateValue(from: key),
              (1...9999).contains(value.year), (1...12).contains(value.month),
              (1...31).contains(value.day) else { return nil }
        var civil = Calendar(identifier: .gregorian)
        civil.timeZone = .gmt
        guard let date = civil.date(from: DateComponents(year: value.year, month: value.month, day: value.day)),
              EncounterCalendarAggregator.dayKey(for: date, calendar: civil) == key else { return nil }
        return value
    }

    fileprivate func interval(in calendar: Calendar) -> DateInterval? {
        let month: Int
        let unit: Calendar.Component
        switch self {
        case let .month(_, value): (month, unit) = (value, .month)
        case .year: (month, unit) = (1, .year)
        }
        guard (1...12).contains(month), (1...9999).contains(yearNumber),
              let date = calendar.date(from: DateComponents(year: yearNumber, month: month, day: 1)) else { return nil }
        return calendar.dateInterval(of: unit, for: date)
    }
}

public struct CoupleRecapPlaceSpot: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let latitude: Double
    public let longitude: Double
    public let visitCount: Int
    public let totalSeconds: TimeInterval
    public let photoCount: Int
    public let visitedDayKeys: [String]
}

public struct CoupleRecapDayHighlight: Hashable, Codable, Sendable, Identifiable {
    public var id: String { dayKey }
    public let dayKey: String
    public let totalSeconds: TimeInterval
    public let photoCount: Int
    public let videoCount: Int
    public let memoPreview: String?
    public let heroPhotoID: UUID?
    public let placeLabel: String?
}

public struct CoupleRecapWeekdayBucket: Hashable, Codable, Sendable, Identifiable {
    public var id: Int { weekday }
    public let weekday: Int
    public let shortLabel: String
    public let totalSeconds: TimeInterval
    public let metDays: Int
}

public struct CoupleRecapTimeOfDayBucket: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let label: String
    public let totalSeconds: TimeInterval
}

public struct CoupleRecapMonthBar: Hashable, Codable, Sendable, Identifiable {
    public var id: Int { month }
    public let month: Int
    public let label: String
    public let totalSeconds: TimeInterval
    public let metDays: Int
}

public struct CoupleRecapReport: Codable, Sendable, Equatable {
    public let period: CoupleRecapPeriod
    public let generatedAt: Date
    public let totalSeconds: TimeInterval
    public let cumulativeSeconds: TimeInterval
    public let metDays: Int
    public let totalDaysInPeriod: Int
    public let encounterCount: Int
    public let longestSessionSeconds: TimeInterval
    public let averageSessionSeconds: TimeInterval
    public let photoCount: Int
    public let videoCount: Int
    public let memoCount: Int
    public let completedWishCount: Int
    public let completedWishTitles: [String]
    public let completedPlanCount: Int
    public let planTitles: [String]
    public let topPlaces: [CoupleRecapPlaceSpot]
    public let allPlaces: [CoupleRecapPlaceSpot]
    public let weekdayDistribution: [CoupleRecapWeekdayBucket]
    public let timeOfDayDistribution: [CoupleRecapTimeOfDayBucket]
    public let monthlyBreakdown: [CoupleRecapMonthBar]
    public let longestDay: CoupleRecapDayHighlight?
    public let featuredPhotoIDs: [UUID]
    public let dayHighlights: [CoupleRecapDayHighlight]

    private enum CodingKeys: String, CodingKey {
        case period, generatedAt, totalSeconds, cumulativeSeconds, metDays, totalDaysInPeriod
        case encounterCount, longestSessionSeconds, averageSessionSeconds, photoCount, videoCount, memoCount
        case completedWishCount, completedWishTitles, completedPlanCount, planTitles
        case topPlaces, allPlaces, weekdayDistribution, timeOfDayDistribution, monthlyBreakdown
        case longestDay, featuredPhotoIDs, dayHighlights
    }

    public init(
        period: CoupleRecapPeriod,
        generatedAt: Date,
        totalSeconds: TimeInterval,
        cumulativeSeconds: TimeInterval = 0,
        metDays: Int,
        totalDaysInPeriod: Int,
        encounterCount: Int,
        longestSessionSeconds: TimeInterval,
        averageSessionSeconds: TimeInterval,
        photoCount: Int,
        videoCount: Int,
        memoCount: Int,
        completedWishCount: Int,
        completedWishTitles: [String],
        completedPlanCount: Int,
        planTitles: [String],
        topPlaces: [CoupleRecapPlaceSpot],
        allPlaces: [CoupleRecapPlaceSpot],
        weekdayDistribution: [CoupleRecapWeekdayBucket],
        timeOfDayDistribution: [CoupleRecapTimeOfDayBucket],
        monthlyBreakdown: [CoupleRecapMonthBar],
        longestDay: CoupleRecapDayHighlight?,
        featuredPhotoIDs: [UUID],
        dayHighlights: [CoupleRecapDayHighlight]
    ) {
        self.period = period
        self.generatedAt = generatedAt
        self.totalSeconds = totalSeconds
        self.cumulativeSeconds = cumulativeSeconds
        self.metDays = metDays
        self.totalDaysInPeriod = totalDaysInPeriod
        self.encounterCount = encounterCount
        self.longestSessionSeconds = longestSessionSeconds
        self.averageSessionSeconds = averageSessionSeconds
        self.photoCount = photoCount
        self.videoCount = videoCount
        self.memoCount = memoCount
        self.completedWishCount = completedWishCount
        self.completedWishTitles = completedWishTitles
        self.completedPlanCount = completedPlanCount
        self.planTitles = planTitles
        self.topPlaces = topPlaces
        self.allPlaces = allPlaces
        self.weekdayDistribution = weekdayDistribution
        self.timeOfDayDistribution = timeOfDayDistribution
        self.monthlyBreakdown = monthlyBreakdown
        self.longestDay = longestDay
        self.featuredPhotoIDs = featuredPhotoIDs
        self.dayHighlights = dayHighlights
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        period = try container.decode(CoupleRecapPeriod.self, forKey: .period)
        generatedAt = try container.decode(Date.self, forKey: .generatedAt)
        totalSeconds = try container.decode(TimeInterval.self, forKey: .totalSeconds)
        cumulativeSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .cumulativeSeconds) ?? totalSeconds
        metDays = try container.decode(Int.self, forKey: .metDays)
        totalDaysInPeriod = try container.decode(Int.self, forKey: .totalDaysInPeriod)
        encounterCount = try container.decode(Int.self, forKey: .encounterCount)
        longestSessionSeconds = try container.decode(TimeInterval.self, forKey: .longestSessionSeconds)
        averageSessionSeconds = try container.decode(TimeInterval.self, forKey: .averageSessionSeconds)
        photoCount = try container.decode(Int.self, forKey: .photoCount)
        videoCount = try container.decode(Int.self, forKey: .videoCount)
        memoCount = try container.decode(Int.self, forKey: .memoCount)
        completedWishCount = try container.decode(Int.self, forKey: .completedWishCount)
        completedWishTitles = try container.decode([String].self, forKey: .completedWishTitles)
        completedPlanCount = try container.decode(Int.self, forKey: .completedPlanCount)
        planTitles = try container.decode([String].self, forKey: .planTitles)
        topPlaces = try container.decode([CoupleRecapPlaceSpot].self, forKey: .topPlaces)
        allPlaces = try container.decode([CoupleRecapPlaceSpot].self, forKey: .allPlaces)
        weekdayDistribution = try container.decode([CoupleRecapWeekdayBucket].self, forKey: .weekdayDistribution)
        timeOfDayDistribution = try container.decode([CoupleRecapTimeOfDayBucket].self, forKey: .timeOfDayDistribution)
        monthlyBreakdown = try container.decode([CoupleRecapMonthBar].self, forKey: .monthlyBreakdown)
        longestDay = try container.decodeIfPresent(CoupleRecapDayHighlight.self, forKey: .longestDay)
        featuredPhotoIDs = try container.decode([UUID].self, forKey: .featuredPhotoIDs)
        dayHighlights = try container.decode([CoupleRecapDayHighlight].self, forKey: .dayHighlights)
    }

    public var hasAnyData: Bool {
        !dayHighlights.isEmpty || completedWishCount > 0 || completedPlanCount > 0
    }
}

public enum CoupleRecapAggregator {
    private static func civilCalendar(_ calendar: Calendar) -> Calendar {
        var civil = Calendar(identifier: .gregorian)
        civil.timeZone = calendar.timeZone
        return civil
    }

    private static func visitSlices(
        _ encounters: [ResolvedEncounter], within bounds: DateInterval?, now: Date, calendar: Calendar,
        visit: (DayEncounterSlice) -> Void
    ) {
        for encounter in encounters {
            var cursor = max(encounter.startedAt, bounds?.start ?? encounter.startedAt)
            while cursor < (bounds?.end ?? .distantFuture),
                  let day = calendar.dateInterval(of: .day, for: cursor),
                  let slice = EncounterCalendarAggregator.makeSlice(
                    encounter, day: day, calendar: calendar, activeReferenceDate: now
                  ) {
                visit(slice)
                guard slice.continuesToNextDay else { break }
                cursor = day.end
            }
        }
    }

    private static func completedPlan(_ plan: PairPlanEvent, today: String) -> Bool {
        plan.lifecycleStatus(asOfDayKey: today) == .past
    }

    public static func availablePeriods(
        encounters: [ResolvedEncounter], placeTagsByDay: [String: [DayPlaceTag]],
        mediaByDay: [String: [DayPhotoAttachment]], memosByDay: [String: String],
        plans: [PairPlanEvent], wishes: [PairWishItem], now: Date = .now, calendar: Calendar = .current
    ) -> [CoupleRecapPeriod] {
        let civil = civilCalendar(calendar)
        let today = EncounterCalendarAggregator.dayKey(for: now, calendar: civil)
        var keys = Set(placeTagsByDay.filter { !$0.value.isEmpty }.keys)
        keys.formUnion(mediaByDay.filter { !$0.value.isEmpty }.keys)
        keys.formUnion(memosByDay.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.keys)
        keys.formUnion(plans.filter { completedPlan($0, today: today) }.map(\.endDayKey))
        keys.formUnion(wishes.filter(\.isCompleted).compactMap(\.completedDayKey))
        visitSlices(encounters, within: nil, now: now, calendar: civil) { keys.insert($0.dayKey) }

        var periods = Set<CoupleRecapPeriod>()
        for key in keys {
            guard let date = CoupleRecapPeriod.parse(key) else { continue }
            periods.insert(.year(year: date.year))
            periods.insert(.month(year: date.year, month: date.month))
        }
        guard !periods.isEmpty || !plans.isEmpty || !wishes.isEmpty else { return [] }
        let current = CalendarDateValue(date: now, calendar: civil)
        periods.insert(.month(year: current.year, month: current.month))
        return periods.sorted { ($0.yearNumber, $0.sortMonth) > ($1.yearNumber, $1.sortMonth) }
    }

    public static func homeArrivalPeriod(
        now: Date = .now, availablePeriods: [CoupleRecapPeriod], calendar: Calendar = .current
    ) -> CoupleRecapPeriod? {
        let civil = civilCalendar(calendar)
        let date = CalendarDateValue(date: now, calendar: civil)
        let year = CoupleRecapPeriod.year(year: date.year - 1)
        if date.month == 1, date.day <= 14, availablePeriods.contains(year) { return year }
        guard date.day <= 10, let previous = civil.date(byAdding: .month, value: -1, to: now) else { return nil }
        let value = CalendarDateValue(date: previous, calendar: civil)
        let month = CoupleRecapPeriod.month(year: value.year, month: value.month)
        return availablePeriods.contains(month) ? month : nil
    }

    public static func buildReport(
        period: CoupleRecapPeriod, encounters: [ResolvedEncounter], placeTagsByDay: [String: [DayPlaceTag]],
        mediaByDay: [String: [DayPhotoAttachment]], memosByDay: [String: String],
        plans: [PairPlanEvent], wishes: [PairWishItem], resolvedRegions: [String: ResolvedPinRegion] = [:],
        now: Date = .now, calendar: Calendar = .current
    ) -> CoupleRecapReport {
        let civil = civilCalendar(calendar)
        let today = EncounterCalendarAggregator.dayKey(for: now, calendar: civil)
        let bounds = period.interval(in: civil)
        let tags = placeTagsByDay.filter { !$0.value.isEmpty && period.contains(dayKey: $0.key) }
        let media = mediaByDay.filter { !$0.value.isEmpty && period.contains(dayKey: $0.key) }
        let memos = memosByDay.mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.value.isEmpty && period.contains(dayKey: $0.key) }
        let wishTitles = wishes.filter { $0.isCompleted && period.contains(dayKey: $0.completedDayKey ?? "") }
            .sorted { ($0.completedDayKey ?? "", $0.id.uuidString) < ($1.completedDayKey ?? "", $1.id.uuidString) }
            .map(\.title)
        let planTitles = plans.filter { completedPlan($0, today: today) && period.contains(dayKey: $0.endDayKey) }
            .sorted { ($0.endDayKey, $0.id.uuidString) < ($1.endDayKey, $1.id.uuidString) }.map(\.title)

        var metKeys = Set<String>()
        var sessionSeconds: [UUID: TimeInterval] = [:]
        var encounterIDs = Set<UUID>()
        var intervals: [String: [DateInterval]] = [:]
        if let bounds {
            visitSlices(encounters, within: bounds, now: now, calendar: civil) { slice in
                metKeys.insert(slice.dayKey)
                encounterIDs.insert(slice.encounterID)
                if let seconds = slice.durationSeconds, let end = slice.sliceEnd {
                    sessionSeconds[slice.encounterID, default: 0] += seconds
                    intervals[slice.dayKey, default: []].append(DateInterval(start: slice.sliceStart, end: end))
                }
            }
        }
        let merged = intervals.mapValues(EncounterCalendarAggregator.mergedDateIntervals)
        let seconds = merged.mapValues { $0.reduce(0) { $0 + $1.duration } }
        let places = placeSpots(tags: tags, media: media, seconds: seconds, regions: resolvedRegions)
        let keys = metKeys.union(tags.keys).union(media.keys).union(memos.keys).sorted()
        var highlights: [CoupleRecapDayHighlight] = []
        var featured: [UUID] = []
        var weekdays = Array(repeating: (seconds: 0.0, days: 0), count: 7)
        var months = Array(repeating: (seconds: 0.0, days: 0), count: 12)
        for key in keys {
            let daySeconds = seconds[key, default: 0]
            if metKeys.contains(key), let date = PairPlanEvent.dayKeyDate(key, calendar: civil) {
                let weekday = civil.component(.weekday, from: date) - 1
                let month = civil.component(.month, from: date) - 1
                weekdays[weekday].seconds += daySeconds
                weekdays[weekday].days += 1
                months[month].seconds += daySeconds
                months[month].days += 1
            }
            let attachments = media[key] ?? []
            let photos = attachments.filter { $0.mediaKind == .photo }.sorted {
                ($0.capturedAt ?? $0.createdAt, $0.id.uuidString) < ($1.capturedAt ?? $1.createdAt, $1.id.uuidString)
            }
            featured.append(contentsOf: photos.map(\.id))
            let place = places.first { $0.visitedDayKeys.contains(key) }?.title ?? tags[key]?.map(\.name).sorted().first
            highlights.append(CoupleRecapDayHighlight(
                dayKey: key, totalSeconds: daySeconds, photoCount: photos.count, videoCount: attachments.count - photos.count,
                memoPreview: memos[key].map { String($0.prefix(100)) }, heroPhotoID: photos.first?.id, placeLabel: place
            ))
        }
        let weekdayLabels = CoreLocalization.usesTraditionalChinese
            ? ["日", "一", "二", "三", "四", "五", "六"]
            : ["日", "月", "火", "水", "木", "金", "土"]
        let weekdayBuckets = weekdays.enumerated().map { index, bucket in
            CoupleRecapWeekdayBucket(weekday: index + 1, shortLabel: weekdayLabels[index],
                                     totalSeconds: bucket.seconds, metDays: bucket.days)
        }
        var bars: [CoupleRecapMonthBar] = []
        if case .year = period {
            bars = months.enumerated().map { index, bucket in
                CoupleRecapMonthBar(month: index + 1, label: "\(index + 1)月", totalSeconds: bucket.seconds, metDays: bucket.days)
            }
        }
        let durations = sessionSeconds.values.sorted()
        let cumulativeLimit = bounds?.end ?? now
        let cumulativeIntervals: [DateInterval] = encounters.compactMap { encounter in
            guard encounter.status == .completed,
                  let end = encounter.endedAt,
                  encounter.startedAt < cumulativeLimit else {
                return nil
            }
            let clampedEnd = min(end, cumulativeLimit)
            guard clampedEnd > encounter.startedAt else { return nil }
            return DateInterval(start: encounter.startedAt, end: clampedEnd)
        }
        let cumulativeSeconds = EncounterCalendarAggregator.mergedDateIntervals(cumulativeIntervals)
            .reduce(0) { $0 + $1.duration }

        return CoupleRecapReport(
            period: period, generatedAt: now, totalSeconds: highlights.reduce(0) { $0 + $1.totalSeconds },
            cumulativeSeconds: cumulativeSeconds,
            metDays: metKeys.count, totalDaysInPeriod: bounds.flatMap { civil.dateComponents([.day], from: $0.start, to: $0.end).day } ?? 0,
            encounterCount: encounterIDs.count, longestSessionSeconds: durations.last ?? 0,
            averageSessionSeconds: durations.isEmpty ? 0 : durations.reduce(0, +) / Double(durations.count),
            photoCount: featured.count, videoCount: highlights.reduce(0) { $0 + $1.videoCount }, memoCount: memos.count,
            completedWishCount: wishTitles.count, completedWishTitles: wishTitles, completedPlanCount: planTitles.count,
            planTitles: planTitles, topPlaces: Array(places.prefix(3)), allPlaces: places,
            weekdayDistribution: weekdayBuckets, timeOfDayDistribution: timeDistribution(merged, calendar: civil),
            monthlyBreakdown: bars, longestDay: highlights.filter { metKeys.contains($0.dayKey) }.max { $0.totalSeconds < $1.totalSeconds },
            featuredPhotoIDs: featured, dayHighlights: highlights
        )
    }

    private static func timeDistribution(_ merged: [String: [DateInterval]], calendar: Calendar) -> [CoupleRecapTimeOfDayBucket] {
        let labels = [("morning", coreText("朝", "上午")), ("afternoon", coreText("昼", "下午")), ("evening", coreText("夕方・夜", "傍晚與夜晚")), ("night", "深夜")]
        var seconds = Array(repeating: 0.0, count: labels.count)
        for key in merged.keys.sorted() {
            for interval in merged[key, default: []] {
                var cursor = interval.start
                while cursor < interval.end, let hour = calendar.dateInterval(of: .hour, for: cursor), hour.end > cursor {
                    let end = min(interval.end, hour.end)
                    let index = switch calendar.component(.hour, from: cursor) {
                    case 6..<12: 0
                    case 12..<18: 1
                    case 18..<24: 2
                    default: 3
                    }
                    seconds[index] += end.timeIntervalSince(cursor)
                    cursor = end
                }
            }
        }
        return labels.enumerated().map { index, label in
            CoupleRecapTimeOfDayBucket(id: label.0, label: label.1, totalSeconds: seconds[index])
        }
    }

    private static func placeSpots(
        tags: [String: [DayPlaceTag]], media: [String: [DayPhotoAttachment]],
        seconds: [String: TimeInterval], regions: [String: ResolvedPinRegion]
    ) -> [CoupleRecapPlaceSpot] {
        let attachments = media.values.flatMap { $0 }
        let photoIDs = Set(attachments.filter { $0.mediaKind == .photo }.map(\.id))
        let journal = JournalSnapshot(dayPhotos: attachments, dayPlaceTags: tags.values.flatMap { $0 })
        let pins = MemoryMapPinBuilder.buildPins(from: journal, pairID: nil).sorted {
            // Prefer an explicit place name for the representative pin across days.
            let lhsRank = $0.hasPlaceTags ? 0 : ($0.title == MemoryMapPinBuilder.formattedDayTitle($0.dayKey) ? 2 : 1)
            let rhsRank = $1.hasPlaceTags ? 0 : ($1.title == MemoryMapPinBuilder.formattedDayTitle($1.dayKey) ? 2 : 1)
            return (lhsRank, $0.dayKey, $0.id) < (rhsRank, $1.dayKey, $1.id)
        }

        struct Cluster {
            var pin: MemoryMapPin
            var days = Set<String>()
            var photoIDs = Set<UUID>()
            var subtitle: String?
        }
        var clusters: [Cluster] = []
        var placesByDay: [String: Set<Int>] = [:]
        for pin in pins {
            var nearest: Int?
            var distance = 150.0
            for index in clusters.indices {
                let meters = clusters[index].pin.coordinate.distanceMeters(to: pin.coordinate)
                if meters <= distance {
                    nearest = index
                    distance = meters
                }
            }
            let index = nearest ?? clusters.count
            if nearest == nil { clusters.append(Cluster(pin: pin)) }
            clusters[index].days.insert(pin.dayKey)
            clusters[index].photoIDs.formUnion(pin.photoIDs.filter { photoIDs.contains($0) })
            if clusters[index].subtitle == nil {
                let region = regions[MapRegionCatalog.coordinateCacheKey(for: pin.coordinate)]
                clusters[index].subtitle = pin.subtitle ?? region?.prefectureCode.flatMap { JapanPrefecture.byCode[$0]?.name }
                    ?? region?.countryName
            }
            placesByDay[pin.dayKey, default: []].insert(index)
        }
        return clusters.map { cluster in
            let days = cluster.days.sorted()
            // The journal records places per day without arrival/departure times.
            // Apportion recorded time equally among that day's distinct places.
            let estimate = days.reduce(0.0) { total, key in
                total + seconds[key, default: 0] / Double(placesByDay[key, default: []].count)
            }
            return CoupleRecapPlaceSpot(
                id: cluster.pin.id, title: cluster.pin.title, subtitle: cluster.subtitle,
                latitude: cluster.pin.coordinate.latitude, longitude: cluster.pin.coordinate.longitude,
                visitCount: days.count, totalSeconds: estimate, photoCount: cluster.photoIDs.count, visitedDayKeys: days
            )
        }.sorted {
            if $0.visitCount != $1.visitCount { return $0.visitCount > $1.visitCount }
            if $0.totalSeconds != $1.totalSeconds { return $0.totalSeconds > $1.totalSeconds }
            return $0.id < $1.id
        }
    }
}
