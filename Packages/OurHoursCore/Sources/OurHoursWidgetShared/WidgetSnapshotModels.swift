import Foundation

public enum OurHoursAppGroup {
    public static let identifier = "group.io.github.inazumimakoto.OurHours"
}

public enum WidgetDeepLink {
    public static let scheme = "ourhours"
    public static let plusWidgetURL = URL(string: "ourhours://plus/widget")!
    public static let homeURL = URL(string: "ourhours://home")!

    public enum Destination: Sendable, Equatable {
        case home, plusWidget
    }

    public static func destination(for url: URL) -> Destination? {
        guard url.scheme?.lowercased() == scheme, url.user == nil, url.password == nil, url.port == nil else {
            return nil
        }
        switch (url.host?.lowercased(), url.path) {
        case ("home", ""), ("home", "/"): return .home
        case ("plus", "/widget"): return .plusWidget
        default: return nil
        }
    }
}

public struct WidgetUpcomingPlan: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let title: String
    public let startDayKey: String
    public let endDayKey: String
    public let symbolName: String

    public init(
        id: UUID,
        title: String,
        startDayKey: String,
        endDayKey: String,
        symbolName: String
    ) {
        self.id = id
        self.title = title
        self.startDayKey = startDayKey
        self.endDayKey = endDayKey
        self.symbolName = symbolName
    }
}

public struct WidgetCalendarDay: Codable, Sendable, Equatable, Hashable {
    public let day: Int
    public let intensityRaw: Int
    public let continuesFromPreviousDay: Bool
    public let continuesToNextDay: Bool

    public init(
        day: Int,
        intensityRaw: Int,
        continuesFromPreviousDay: Bool = false,
        continuesToNextDay: Bool = false
    ) {
        self.day = day
        self.intensityRaw = intensityRaw
        self.continuesFromPreviousDay = continuesFromPreviousDay
        self.continuesToNextDay = continuesToNextDay
    }
}

public struct WidgetSharedSnapshot: Codable, Sendable, Equatable {
    public let generatedAt: Date
    public let isPaired: Bool
    public let isPlusActive: Bool
    public let partnerName: String
    public let isTogetherNow: Bool
    public let activeSessionStartDate: Date?
    public let daysTogether: Int?
    public let monthlySeconds: TimeInterval
    public let monthlyMetDays: Int
    public let lifetimeSeconds: TimeInterval
    public let localBubbleColorRaw: String
    public let partnerBubbleColorRaw: String?
    public let nextPlan: WidgetUpcomingPlan?
    public let calendarYear: Int
    public let calendarMonth: Int
    public let monthlyCalendarDays: [WidgetCalendarDay]
    public let mascotAppearanceKey: String
    public let localMascotPNG: Data?
    public let partnerMascotPNG: Data?
    public let pairMascotPNG: Data?

    private enum CodingKeys: String, CodingKey {
        case generatedAt
        case isPaired
        case isPlusActive
        case partnerName
        case isTogetherNow
        case activeSessionStartDate
        case daysTogether
        case monthlySeconds
        case monthlyMetDays
        case lifetimeSeconds
        case localBubbleColorRaw
        case partnerBubbleColorRaw
        case nextPlan
        case calendarYear
        case calendarMonth
        case monthlyCalendarDays
        case mascotAppearanceKey
        case localMascotPNG
        case partnerMascotPNG
        case pairMascotPNG
    }

    public init(
        generatedAt: Date,
        isPaired: Bool,
        isPlusActive: Bool,
        partnerName: String,
        isTogetherNow: Bool,
        activeSessionStartDate: Date?,
        daysTogether: Int?,
        monthlySeconds: TimeInterval,
        monthlyMetDays: Int,
        lifetimeSeconds: TimeInterval,
        localBubbleColorRaw: String,
        partnerBubbleColorRaw: String?,
        nextPlan: WidgetUpcomingPlan?,
        calendarYear: Int? = nil,
        calendarMonth: Int? = nil,
        monthlyCalendarDays: [WidgetCalendarDay] = [],
        mascotAppearanceKey: String = "",
        localMascotPNG: Data? = nil,
        partnerMascotPNG: Data? = nil,
        pairMascotPNG: Data? = nil
    ) {
        self.generatedAt = generatedAt
        self.isPaired = isPaired
        self.isPlusActive = isPlusActive
        self.partnerName = partnerName
        self.isTogetherNow = isTogetherNow
        self.activeSessionStartDate = activeSessionStartDate
        self.daysTogether = daysTogether
        self.monthlySeconds = monthlySeconds
        self.monthlyMetDays = monthlyMetDays
        self.lifetimeSeconds = lifetimeSeconds
        self.localBubbleColorRaw = localBubbleColorRaw
        self.partnerBubbleColorRaw = partnerBubbleColorRaw
        self.nextPlan = nextPlan
        let comps = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: generatedAt)
        self.calendarYear = calendarYear ?? (comps.year ?? 2026)
        self.calendarMonth = calendarMonth ?? (comps.month ?? 1)
        self.monthlyCalendarDays = monthlyCalendarDays
        self.mascotAppearanceKey = mascotAppearanceKey
        self.localMascotPNG = localMascotPNG
        self.partnerMascotPNG = partnerMascotPNG
        self.pairMascotPNG = pairMascotPNG
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let generatedAt = try container.decode(Date.self, forKey: .generatedAt)
        self.generatedAt = generatedAt
        self.isPaired = try container.decode(Bool.self, forKey: .isPaired)
        self.isPlusActive = try container.decode(Bool.self, forKey: .isPlusActive)
        self.partnerName = try container.decode(String.self, forKey: .partnerName)
        self.isTogetherNow = try container.decode(Bool.self, forKey: .isTogetherNow)
        self.activeSessionStartDate = try container.decodeIfPresent(Date.self, forKey: .activeSessionStartDate)
        self.daysTogether = try container.decodeIfPresent(Int.self, forKey: .daysTogether)
        self.monthlySeconds = try container.decode(TimeInterval.self, forKey: .monthlySeconds)
        self.monthlyMetDays = try container.decode(Int.self, forKey: .monthlyMetDays)
        self.lifetimeSeconds = try container.decode(TimeInterval.self, forKey: .lifetimeSeconds)
        self.localBubbleColorRaw = try container.decode(String.self, forKey: .localBubbleColorRaw)
        self.partnerBubbleColorRaw = try container.decodeIfPresent(String.self, forKey: .partnerBubbleColorRaw)
        self.nextPlan = try container.decodeIfPresent(WidgetUpcomingPlan.self, forKey: .nextPlan)

        let comps = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: generatedAt)
        self.calendarYear = try container.decodeIfPresent(Int.self, forKey: .calendarYear) ?? (comps.year ?? 2026)
        self.calendarMonth = try container.decodeIfPresent(Int.self, forKey: .calendarMonth) ?? (comps.month ?? 1)
        self.monthlyCalendarDays = try container.decodeIfPresent([WidgetCalendarDay].self, forKey: .monthlyCalendarDays) ?? []
        self.mascotAppearanceKey = try container.decodeIfPresent(String.self, forKey: .mascotAppearanceKey) ?? ""
        self.localMascotPNG = try container.decodeIfPresent(Data.self, forKey: .localMascotPNG)
        self.partnerMascotPNG = try container.decodeIfPresent(Data.self, forKey: .partnerMascotPNG)
        self.pairMascotPNG = try container.decodeIfPresent(Data.self, forKey: .pairMascotPNG)
    }

    public static let placeholder: WidgetSharedSnapshot = {
        let generated = Date(timeIntervalSince1970: 1_793_088_000)
        let comps = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: generated)
        return WidgetSharedSnapshot(
            generatedAt: generated,
            isPaired: true,
            isPlusActive: true,
            partnerName: coreText("はる", "小晴"),
            isTogetherNow: false,
            activeSessionStartDate: nil,
            daysTogether: 365,
            monthlySeconds: 132_600,
            monthlyMetDays: 8,
            lifetimeSeconds: 2_480_400,
            localBubbleColorRaw: "skyBlue",
            partnerBubbleColorRaw: "sakuraPink",
            nextPlan: WidgetUpcomingPlan(
                id: UUID(uuidString: "02E311FE-7BFD-4F40-9EB5-3B4D4C2188BE")!,
                title: coreText("紅葉を見に行く", "一起去賞楓"),
                startDayKey: "2026-11-07",
                endDayKey: "2026-11-07",
                symbolName: "leaf.fill"
            ),
            calendarYear: comps.year ?? 2026,
            calendarMonth: comps.month ?? 10,
            monthlyCalendarDays: [
                WidgetCalendarDay(day: 2, intensityRaw: 2),
                WidgetCalendarDay(day: 4, intensityRaw: 3),
                WidgetCalendarDay(day: 10, intensityRaw: 2, continuesFromPreviousDay: false, continuesToNextDay: true),
                WidgetCalendarDay(day: 11, intensityRaw: 2, continuesFromPreviousDay: true, continuesToNextDay: false),
                WidgetCalendarDay(day: 14, intensityRaw: 1),
                WidgetCalendarDay(day: 18, intensityRaw: 3),
                WidgetCalendarDay(day: 21, intensityRaw: 2),
                WidgetCalendarDay(day: 25, intensityRaw: 3)
            ]
        )
    }()
}

public enum WidgetSnapshotStore {
    public static let storageKey = "ourhours.widget.snapshot.v1"
    private static let fileName = "widget-snapshot.v1.json"
    private static let localMascotFileName = "widget-mascot-local.png"
    private static let partnerMascotFileName = "widget-mascot-partner.png"
    private static let pairMascotFileName = "widget-mascot-pair.png"

    public static var isAppGroupContainerAvailable: Bool {
        containerFileURL(suiteName: OurHoursAppGroup.identifier, fileName: fileName) != nil
    }

    public static func load(suiteName: String = OurHoursAppGroup.identifier) -> WidgetSharedSnapshot? {
        if let fileURL = containerFileURL(suiteName: suiteName, fileName: fileName),
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(WidgetSharedSnapshot.self, from: data) {
            return decoded
        }
        guard let data = UserDefaults(suiteName: suiteName)?.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSharedSnapshot.self, from: data)
    }

    public static func save(_ snapshot: WidgetSharedSnapshot, suiteName: String = OurHoursAppGroup.identifier) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        if let fileURL = containerFileURL(suiteName: suiteName, fileName: fileName) {
            try? data.write(to: fileURL, options: .atomic)
        }
        UserDefaults(suiteName: suiteName)?.set(data, forKey: storageKey)
    }

    public static func saveMascotImages(
        local: Data?,
        partner: Data?,
        suiteName: String = OurHoursAppGroup.identifier
    ) {
        if let url = containerFileURL(suiteName: suiteName, fileName: localMascotFileName) {
            if let local {
                try? local.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
        if let url = containerFileURL(suiteName: suiteName, fileName: partnerMascotFileName) {
            if let partner {
                try? partner.write(to: url, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    public static func loadMascotImages(suiteName: String = OurHoursAppGroup.identifier) -> (local: Data?, partner: Data?) {
        let localData = containerFileURL(suiteName: suiteName, fileName: localMascotFileName)
            .flatMap { try? Data(contentsOf: $0) }
        let partnerData = containerFileURL(suiteName: suiteName, fileName: partnerMascotFileName)
            .flatMap { try? Data(contentsOf: $0) }
        return (localData, partnerData)
    }

    public static func savePairMascotImage(
        _ data: Data?,
        suiteName: String = OurHoursAppGroup.identifier
    ) {
        guard let url = containerFileURL(suiteName: suiteName, fileName: pairMascotFileName) else { return }
        if let data {
            try? data.write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    public static func loadPairMascotImage(suiteName: String = OurHoursAppGroup.identifier) -> Data? {
        containerFileURL(suiteName: suiteName, fileName: pairMascotFileName)
            .flatMap { try? Data(contentsOf: $0) }
    }

    public static func clear(suiteName: String = OurHoursAppGroup.identifier) {
        for name in [fileName, localMascotFileName, partnerMascotFileName, pairMascotFileName] {
            if let fileURL = containerFileURL(suiteName: suiteName, fileName: name) {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
        UserDefaults(suiteName: suiteName)?.removeObject(forKey: storageKey)
    }

    private static func containerFileURL(suiteName: String, fileName: String) -> URL? {
        guard suiteName == OurHoursAppGroup.identifier,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName) else {
            return nil
        }
        return root.appendingPathComponent(fileName, isDirectory: false)
    }
}
