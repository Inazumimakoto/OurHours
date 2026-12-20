import Foundation
import OurHoursCore
import UserNotifications

struct CyclePreferences: Codable, Equatable {
    var isTrackingEnabled = false
    var isHiddenFromSettings = false
    var hasAcknowledgedDisclaimer = false
    // Consent belongs to this particular partner.
    var sharingPairID: UUID?
    var consentUpdatedAt: Date = .distantPast
    var showPartnerCycle = true
    var selfNotificationsEnabled = false
    var partnerNotificationsEnabled = false
    var profile = CycleProfileData()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isTrackingEnabled = try c.decodeIfPresent(Bool.self, forKey: .isTrackingEnabled) ?? false
        isHiddenFromSettings = try c.decodeIfPresent(Bool.self, forKey: .isHiddenFromSettings) ?? false
        hasAcknowledgedDisclaimer = try c.decodeIfPresent(Bool.self, forKey: .hasAcknowledgedDisclaimer) ?? false
        sharingPairID = try c.decodeIfPresent(UUID.self, forKey: .sharingPairID)
        consentUpdatedAt = try c.decodeIfPresent(Date.self, forKey: .consentUpdatedAt) ?? .distantPast
        showPartnerCycle = try c.decodeIfPresent(Bool.self, forKey: .showPartnerCycle) ?? true
        selfNotificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .selfNotificationsEnabled) ?? false
        partnerNotificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .partnerNotificationsEnabled) ?? false
        profile = try c.decodeIfPresent(CycleProfileData.self, forKey: .profile) ?? CycleProfileData()
    }

    func shares(with pairID: UUID) -> Bool {
        isTrackingEnabled && sharingPairID == pairID
    }

    static func load(in directory: URL) throws -> Self {
        do {
            return try JSONDecoder().decode(Self.self, from: Data(contentsOf: directory.appendingPathComponent("PrivateCycle/cycle.json")))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return Self()
        }
    }

    func save(in directory: URL) throws {
        var privateDirectory = directory.appendingPathComponent("PrivateCycle", isDirectory: true)
        try FileManager.default.createDirectory(at: privateDirectory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try privateDirectory.setResourceValues(values)
        try JSONEncoder().encode(self).write(to: privateDirectory.appendingPathComponent("cycle.json"),
                                             options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

@MainActor
enum CycleNotifications {
    private static var pending: Task<Void, Never>?

    static func update(own: CycleForecastSnapshot?, partner: CycleForecastSnapshot?) {
        let previous = pending
        previous?.cancel()
        pending = Task {
            // A subsequent update can supersede scheduling, but a withdrawal must
            // still clear delivered reminders before the next partner is scheduled.
            await previous?.value
            let center = UNUserNotificationCenter.current()
            let requests = await center.pendingNotificationRequests()
            let old = requests.map(\.identifier).filter { $0.hasPrefix("ourhours.cycle.") }
            center.removePendingNotificationRequests(withIdentifiers: old)
            let delivered = await center.deliveredNotifications().map { $0.request.identifier }
            center.removeDeliveredNotifications(withIdentifiers: delivered.filter { id in
                (own == nil && id.hasPrefix("ourhours.cycle.self.")) ||
                (partner == nil && id.hasPrefix("ourhours.cycle.partner."))
            })
            guard !Task.isCancelled else { return }
            let status = await center.notificationSettings().authorizationStatus
            guard [.authorized, .provisional, .ephemeral].contains(status) else { return }

            var upcoming: [(Date, UNNotificationRequest)] = []
            for (isPartner, forecast) in [(false, own), (true, partner)] {
                guard let forecast, let expected = forecast.expectedStart else { continue }
                // During a delay, only the original reminder is actionable.
                let starts = forecast.delayedDays > 0 ? [expected] : forecast.predictedPeriods.prefix(2).map(\.lowerBound)
                for start in starts {
                    for offset in isPartner ? [-3, 0] : [-3, 0, 2] {
                        let day = start.addingCycleDays(offset)
                        var parts = DateComponents(year: day.year, month: day.month, day: day.day, hour: 9)
                        parts.calendar = CalendarDateValue.gregorianCurrent
                        guard let date = parts.date, date > Date() else { continue }
                        let content = UNMutableNotificationContent()
                        content.title = "OurHours"
                        if isPartner {
                            content.body = offset < 0 ? OHText("そろそろ、ふたりで無理のない予定を。", "這幾天，安排些兩個人都能輕鬆享受的行程吧。") : OHText("今日はパートナーがゆっくり過ごせるよう、気にかけてみて。", "今天多關心另一半，讓對方好好休息吧。")
                        } else {
                            content.body = offset < 0 ? OHText("あと3日ほどで生理予定日の目安です。", "預計月經會在約 3 天後開始。") :
                                offset == 0 ? OHText("今日から生理予定日の目安です。", "預計月經會在今天開始。") : OHText("そろそろ始まりましたか？ カレンダーから記録できます。", "月經來了嗎？可以在行事曆裡記錄喔。")
                        }
                        content.sound = .default
                        let owner = isPartner ? "partner" : "self"
                        let id = "ourhours.cycle.\(owner).\(day.year)-\(day.month)-\(day.day).\(offset)"
                        upcoming.append((date, UNNotificationRequest(identifier: id, content: content,
                            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))))
                    }
                }
            }
            let capacity = min(8, max(0, 64 - (requests.count - old.count)))
            for (_, request) in upcoming.sorted(by: { $0.0 < $1.0 }).prefix(capacity) {
                guard !Task.isCancelled else { return }
                try? await center.add(request)
            }
        }
    }
}
