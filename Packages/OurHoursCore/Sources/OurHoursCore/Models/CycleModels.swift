import Foundation

public struct CyclePeriodRecord: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let startDate: CalendarDateValue
    public var endDate: CalendarDateValue?
    public var updatedAt: Date

    public init(id: UUID = UUID(), startDate: CalendarDateValue, endDate: CalendarDateValue? = nil, updatedAt: Date = .now) {
        self.id = id
        self.startDate = startDate
        self.endDate = endDate
        self.updatedAt = updatedAt
    }
}

public struct CycleProfileData: Codable, Equatable, Sendable {
    public var defaultCycleLengthDays = 28
    public var defaultPeriodLengthDays = 5
    public var periods: [CyclePeriodRecord] = []
    public private(set) var pmsDays: [CalendarDateValue] = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        defaultCycleLengthDays = min(45, max(21, try fields.decodeIfPresent(Int.self, forKey: .defaultCycleLengthDays) ?? 28))
        defaultPeriodLengthDays = min(10, max(2, try fields.decodeIfPresent(Int.self, forKey: .defaultPeriodLengthDays) ?? 5))
        periods = try fields.decodeIfPresent([CyclePeriodRecord].self, forKey: .periods) ?? []
        pmsDays = Array(Set(try fields.decodeIfPresent([CalendarDateValue].self, forKey: .pmsDays) ?? [])).sorted()
        // Keep overlap trimming for explicit edits and forecast(today:) so an out-of-range
        // future start in decoded data cannot shorten a historical period before filtering.
        self = normalized(trimOverlaps: false)
    }

    public func normalized(through maxStartDate: CalendarDateValue? = nil, trimOverlaps: Bool = true) -> Self {
        var result = self
        let eligible = maxStartDate.map { limit in periods.filter { $0.startDate <= limit } } ?? periods
        let ordered = eligible.sorted { a, b in
            if a.startDate != b.startDate { return a.startDate < b.startDate }
            if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            if a.id != b.id { return a.id.uuidString < b.id.uuidString }
            return (a.endDate ?? a.startDate) > (b.endDate ?? b.startDate)
        }
        var unique: [CyclePeriodRecord] = []
        for var record in ordered where unique.last?.startDate != record.startDate {
            if let end = record.endDate { record.endDate = max(end, record.startDate) }
            if trimOverlaps, let last = unique.indices.last, let end = unique[last].endDate, end >= record.startDate {
                unique[last].endDate = record.startDate.addingCycleDays(-1)
            }
            unique.append(record)
        }
        result.periods = unique
        return result
    }

    public mutating func startPeriod(on day: CalendarDateValue, now: Date = .now) {
        guard !periods.contains(where: { $0.startDate == day }) else { return }
        periods.append(.init(startDate: day, updatedAt: now))
        self = normalized()
    }

    public mutating func setPeriodEnd(id: UUID, endDate: CalendarDateValue?, now: Date = .now) {
        guard let index = periods.firstIndex(where: { $0.id == id }) else { return }
        periods[index].endDate = endDate
        periods[index].updatedAt = now
        self = normalized()
    }

    public mutating func deletePeriod(id: UUID) {
        periods.removeAll { $0.id == id }
        self = normalized()
    }

    public mutating func togglePMS(on day: CalendarDateValue) {
        if pmsDays.contains(day) {
            pmsDays.removeAll { $0 == day }
        } else {
            pmsDays.append(day)
            pmsDays.sort()
        }
    }
}

// A withdrawal cannot carry dates or even the owner's default lengths.
public struct SyncedCycleData: Codable, Equatable, Sendable {
    public let pairID: UUID
    public let profile: CycleProfileData?
    public let updatedAt: Date
    /// Kept on opt-ins so an offline profile edit cannot outvote a withdrawal
    /// written to the other database. Legacy slots only have their data version.
    public let consentUpdatedAt: Date?
    public var decisionDate: Date { isSharingEnabled ? consentUpdatedAt ?? updatedAt : updatedAt }
    public var isSharingEnabled: Bool { profile != nil }

    public init(pairID: UUID, profile: CycleProfileData?, updatedAt: Date, consentUpdatedAt: Date? = nil) {
        self.consentUpdatedAt = profile == nil ? nil : consentUpdatedAt
        self.pairID = pairID
        self.profile = profile
        self.updatedAt = updatedAt
    }

    /// Only a later explicit opt-in can supersede a server withdrawal.
    public func withdrawsConsent(lastDecision: Date) -> Bool {
        !isSharingEnabled && updatedAt >= lastDecision
    }

    /// Resolve the owner's upload against the private consent decision. Edits to a
    /// profile can advance its journal timestamp without renewing that decision.
    public static func outbound(pairID: UUID, consentUpdatedAt: Date, profile: CycleProfileData?,
                                local: Self?, remote: Self?, now: Date = .now) -> Self? {
        if let remote, remote.withdrawsConsent(lastDecision: consentUpdatedAt) {
            if let local, !local.isSharingEnabled { return preferred(local, remote) }
            return remote
        }
        if let remote, remote.isSharingEnabled {
            let localDecision = max(consentUpdatedAt, local?.decisionDate ?? .distantPast)
            // A newer explicit opt-in from another device must not be overturned by a stale local OFF.
            if profile == nil, remote.decisionDate > localDecision {
                return remote
            }
            // A returning device with older data and no unpushed local edits must not overwrite
            // a newer server opt-in or newer server profile with its stale snapshot.
            if profile != nil,
               remote.decisionDate > consentUpdatedAt
                || (local?.profile == profile && remote.updatedAt > (local?.updatedAt ?? .distantPast)) {
                return remote
            }
        }
        let current: Self?
        if let local, let remote { current = preferred(local, remote) }
        else { current = local ?? remote }
        if current?.profile == profile,
           profile == nil || (current?.decisionDate ?? .distantPast) >= consentUpdatedAt {
            return current
        }
        let floor = max(consentUpdatedAt, local?.updatedAt ?? .distantPast, remote?.updatedAt ?? .distantPast)
        let decision = max(consentUpdatedAt, current?.decisionDate ?? .distantPast)
        return Self(pairID: pairID, profile: profile, updatedAt: max(now, floor.addingTimeInterval(0.001)),
                    consentUpdatedAt: decision)
    }

    public static func preferredSlot(in primary: PartnerSyncEnvelope?, legacy: PartnerSyncEnvelope?,
                                     sender: PeerRole, pairID: UUID, omissionClearsCache: Bool = true) -> Self? {
        let copies = [primary, legacy].compactMap { $0 }.filter { $0.pairID == pairID && $0.senderRole == sender }
        var newest: Self?
        var lastOmission: Date?
        for envelope in copies {
            if let slot = envelope.journal.roleCycles[sender.shortCode], slot.pairID == pairID {
                newest = newest.map { preferred($0, slot) } ?? slot
            } else {
                lastOmission = max(lastOmission ?? .distantPast, envelope.updatedAt)
            }
        }
        // Earlier clients may omit the slot. A later omission invalidates cached
        // dates without assigning a withdrawal timestamp on behalf of that client.
        if omissionClearsCache, let newest, newest.isSharingEnabled,
           let lastOmission, lastOmission >= newest.updatedAt { return nil }
        return newest
    }

    public static func preferred(_ lhs: Self, _ rhs: Self) -> Self {
        if lhs.decisionDate != rhs.decisionDate { return lhs.decisionDate > rhs.decisionDate ? lhs : rhs }
        if lhs.isSharingEnabled != rhs.isSharingEnabled { return lhs.isSharingEnabled ? rhs : lhs }
        if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt ? lhs : rhs }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let left = (try? encoder.encode(lhs)) ?? Data()
        let right = (try? encoder.encode(rhs)) ?? Data()
        return left.lexicographicallyPrecedes(right) ? rhs : lhs
    }
}

extension JournalSnapshot {
    /// Envelopes carry only their sender's cycle slot, even when both profiles are cached locally.
    public mutating func retainCycleSlot(of sender: PeerRole, for pairID: UUID) {
        roleCycles = roleCycles.filter { $0.key == sender.shortCode && $0.value.pairID == pairID }
    }
}
