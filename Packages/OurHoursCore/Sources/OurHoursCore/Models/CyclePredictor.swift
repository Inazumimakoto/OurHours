import Foundation

extension CalendarDateValue {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    public func addingCycleDays(_ days: Int) -> Self {
        Self(date: toDate(calendar: Self.utc).addingTimeInterval(Double(days) * 86400), calendar: Self.utc)
    }

    func daysUntil(_ other: Self) -> Int {
        Int((other.toDate(calendar: Self.utc).timeIntervalSince(toDate(calendar: Self.utc)) / 86400).rounded())
    }
}

public enum CycleMark: Int, CaseIterable, Sendable {
    case period, predictedPeriod, manualPMS, predictedPMS
}

public struct CycleForecastSnapshot: Sendable {
    public let today: CalendarDateValue
    public let cycleDays: Int
    public let periodDays: Int
    public let pmsLeadDays: Int
    public let expectedStart: CalendarDateValue?
    public let delayedDays: Int
    public let ongoingStart: CalendarDateValue?
    public let predictedPeriods: [ClosedRange<CalendarDateValue>]
    public let predictedPMS: [ClosedRange<CalendarDateValue>]
    fileprivate let provisional: ClosedRange<CalendarDateValue>?
    fileprivate let recorded: [ClosedRange<CalendarDateValue>]
    fileprivate let manual: [CalendarDateValue]

    public var hasRecords: Bool { !recorded.isEmpty || !manual.isEmpty }

    public func marks(on day: CalendarDateValue) -> [CycleMark] { marks(in: day...day) }

    public func marks(in range: ClosedRange<CalendarDateValue>) -> [CycleMark] {
        // Recorded intervals are disjoint and sorted. A long trip costs the same as a single day.
        var result: [CycleMark] = []
        let i = recorded.firstIndexMatching { $0.upperBound >= range.lowerBound }
        if i < recorded.count, recorded[i].lowerBound <= range.upperBound { result.append(.period) }
        if provisional?.overlaps(range) == true || predictedPeriods.contains(where: range.overlaps) { result.append(.predictedPeriod) }
        let p = manual.firstIndexMatching { $0 >= range.lowerBound }
        if p < manual.count, manual[p] <= range.upperBound { result.append(.manualPMS) }
        let visiblePMS = predictedPMS.dropFirst(delayedDays > 0 ? 1 : 0)
        if visiblePMS.contains(where: range.overlaps) { result.append(.predictedPMS) }
        return result
    }
}

private extension Array {
    func firstIndexMatching(_ predicate: (Element) -> Bool) -> Int {
        var low = 0
        var high = count
        while low < high {
            let mid = low + (high - low) / 2
            if predicate(self[mid]) { high = mid } else { low = mid + 1 }
        }
        return low
    }
}

public enum CyclePredictor {
    public static func forecast(_ data: CycleProfileData, today: CalendarDateValue) -> CycleForecastSnapshot {
        let records = data.normalized(through: today).periods
        let intervals = zip(records, records.dropFirst()).map { $0.startDate.daysUntil($1.startDate) }
        let durations = records.compactMap { r in r.endDate.map { r.startDate.daysUntil($0) + 1 } }
        let cycle = estimate(intervals, bounds: 21...45, fallback: data.defaultCycleLengthDays)
        let length = estimate(durations, bounds: 2...10, fallback: data.defaultPeriodLengthDays)
        let manual = Array(Set(data.pmsDays)).sorted()
        let offsets = records.reversed().lazy.compactMap { record -> Int? in
            let i = manual.firstIndexMatching { $0 >= record.startDate.addingCycleDays(-10) }
            guard i < manual.count, manual[i] < record.startDate else { return nil }
            return manual[i].daysUntil(record.startDate)
        }.prefix(6)
        let lead = offsets.isEmpty ? 5 : Int((Double(offsets.reduce(0, +)) / Double(offsets.count)).rounded())
        var recorded: [ClosedRange<CalendarDateValue>] = []
        var provisional: ClosedRange<CalendarDateValue>?
        for (index, r) in records.enumerated() {
            var provisionalEnd = r.startDate.addingCycleDays(length - 1)
            if r.endDate == nil, index + 1 < records.count {
                provisionalEnd = min(provisionalEnd, records[index + 1].startDate.addingCycleDays(-1))
            }
            let end = r.endDate ?? min(provisionalEnd, today)
            if r.endDate == nil, provisionalEnd > today {
                provisional = today.addingCycleDays(1)...provisionalEnd
            }
            if let last = recorded.last, r.startDate <= last.upperBound {
                recorded[recorded.count - 1] = last.lowerBound...max(last.upperBound, end)
            } else {
                recorded.append(r.startDate...end)
            }
        }
        let latest = records.last
        let expected = latest?.startDate.addingCycleDays(cycle)
        let delay = max(0, expected?.daysUntil(today) ?? 0)
        var periods: [ClosedRange<CalendarDateValue>] = []
        var pms: [ClosedRange<CalendarDateValue>] = []
        if let expected {
            for n in 0..<6 {
                let start = max(expected, today).addingCycleDays(n * cycle)
                periods.append(start...start.addingCycleDays(length - 1))
                // Keep the original PMS window for the overdue estimate. Its elapsed
                // window is excluded from display instead of sliding through past days.
                let pmsAnchor = n == 0 ? expected : start
                pms.append(pmsAnchor.addingCycleDays(-lead)...pmsAnchor.addingCycleDays(-1))
            }
        }
        let ongoing = latest.flatMap { record in
            record.endDate == nil && today < record.startDate.addingCycleDays(max(length, 10)) ? record.startDate : nil
        }
        return .init(today: today, cycleDays: cycle, periodDays: length, pmsLeadDays: lead,
                     expectedStart: expected, delayedDays: delay, ongoingStart: ongoing,
                     predictedPeriods: periods, predictedPMS: pms, provisional: provisional, recorded: recorded, manual: manual)
    }

    private static func estimate(_ values: [Int], bounds: ClosedRange<Int>, fallback: Int) -> Int {
        let samples = values.reversed().filter(bounds.contains).prefix(6)
        guard !samples.isEmpty else { return min(bounds.upperBound, max(bounds.lowerBound, fallback)) }
        var total = 0
        var weights = 0
        for (index, days) in samples.enumerated() {
            total += days * (6 - index)
            weights += 6 - index
        }
        return Int((Double(total) / Double(weights)).rounded())
    }
}
