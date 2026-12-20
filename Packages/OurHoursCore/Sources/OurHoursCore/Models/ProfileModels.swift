import Foundation
import OurHoursWidgetShared

public enum BubbleColorTheme: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case clear
    case skyBlue
    case sakuraPink
    case lavender
    case mint
    case honeyYellow
    case coral
    case peachCream
    case matcha
    case sodaPop
    case berryRose
    case sunsetGlow
    case oceanDeep
    case moonlight
    case champagneGold
    case auroraPrism
    case snowCrystal
    case santaRuby
    case chocoMocha
    case crimsonDawn
    case easterPastel
    case milkyWay
    case passportBlue
    case dreamyAurora
    case roseQuartz
    case midnightGalaxy
    case pearlIridescent

    public static let starterColors: [BubbleColorTheme] = [
        .clear,
        .skyBlue,
        .sakuraPink,
        .lavender,
        .mint,
        .honeyYellow,
        .coral
    ]

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .clear: "透明"
        case .skyBlue: coreText("みずいろ", "天空藍")
        case .sakuraPink: coreText("さくらピンク", "櫻花粉")
        case .lavender: coreText("ラベンダー", "薰衣草紫")
        case .mint: coreText("ミント", "薄荷綠")
        case .honeyYellow: coreText("はちみつ", "蜂蜜黃")
        case .coral: coreText("コーラル", "珊瑚橘")
        case .peachCream: coreText("ももクリーム", "蜜桃奶霜")
        case .matcha: coreText("まっちゃ", "抹茶綠")
        case .sodaPop: coreText("ソーダ", "蘇打藍")
        case .berryRose: coreText("ベリーローズ", "莓果玫瑰")
        case .sunsetGlow: coreText("ゆうやけ", "晚霞")
        case .oceanDeep: coreText("うみいろ", "深海藍")
        case .moonlight: coreText("つきあかり", "月光")
        case .champagneGold: coreText("シャンパン", "香檳金")
        case .auroraPrism: coreText("オーロラ", "極光")
        case .snowCrystal: coreText("ゆきホワイト", "初雪白")
        case .santaRuby: coreText("サンタルビー", "聖誕寶石紅")
        case .chocoMocha: coreText("ショコラ", "巧克力摩卡")
        case .crimsonDawn: coreText("あけぼの紅", "晨曦紅")
        case .easterPastel: coreText("イースターパステル", "復活節粉彩")
        case .milkyWay: coreText("あまのがわ", "銀河")
        case .passportBlue: coreText("トラベルブルー", "旅行藍")
        case .dreamyAurora: coreText("ドリームオーロラ", "夢幻極光")
        case .roseQuartz: coreText("ローズクォーツ", "粉晶")
        case .midnightGalaxy: coreText("ミッドナイト銀河", "午夜星河")
        case .pearlIridescent: coreText("パールオーロラ", "珍珠極光")
        }
    }
}

/// Timezone-safe calendar date (YYYY-MM-DD) for birthdays and anniversaries.
public struct CalendarDateValue: Codable, Sendable, Equatable, Hashable, Comparable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public static var gregorianCurrent: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }

    public init(date: Date, calendar: Calendar = Self.gregorianCurrent) {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        self.year = comps.year ?? 2000
        self.month = comps.month ?? 1
        self.day = comps.day ?? 1
    }

    public func toDate(calendar: Calendar = Self.gregorianCurrent) -> Date {
        let comps = DateComponents(year: year, month: month, day: day, hour: 12)
        return calendar.date(from: comps) ?? Date()
    }

    public var formattedJapanese: String {
        "\(year)年\(month)月\(day)日"
    }

    public static func < (lhs: CalendarDateValue, rhs: CalendarDateValue) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }
}

public struct SyncedRoleProfile: Codable, Sendable, Equatable {
    public let bubbleColor: BubbleColorTheme
    public let birthday: CalendarDateValue?
    public let avatarAssetID: UUID?
    public let expression: BubbleExpression
    public let expressionRotationPool: [BubbleExpression]
    public let decorations: BubbleDecorationLoadout
    public let plusEntitlement: SyncedPlusEntitlement?
    public let updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case bubbleColor
        case birthday
        case avatarAssetID
        case expression
        case expressionRotationPool
        case decorations
        case plusEntitlement
        case updatedAt
    }

    public init(
        bubbleColor: BubbleColorTheme,
        birthday: CalendarDateValue?,
        avatarAssetID: UUID? = nil,
        expression: BubbleExpression = .classic,
        expressionRotationPool: [BubbleExpression] = [],
        decorations: BubbleDecorationLoadout = .none,
        plusEntitlement: SyncedPlusEntitlement? = nil,
        updatedAt: Date
    ) {
        self.bubbleColor = bubbleColor
        self.birthday = birthday
        self.avatarAssetID = avatarAssetID
        self.expression = expression
        self.expressionRotationPool = Self.deduplicated(expressionRotationPool)
        self.decorations = decorations
        self.plusEntitlement = plusEntitlement
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawColor = try container.decodeIfPresent(String.self, forKey: .bubbleColor)
        bubbleColor = rawColor.flatMap(BubbleColorTheme.init(rawValue:)) ?? .skyBlue
        birthday = try container.decodeIfPresent(CalendarDateValue.self, forKey: .birthday)
        avatarAssetID = try container.decodeIfPresent(UUID.self, forKey: .avatarAssetID)
        let rawExpression = try container.decodeIfPresent(String.self, forKey: .expression)
        expression = rawExpression.flatMap(BubbleExpression.init(rawValue:)) ?? .classic
        let rawPool = try container.decodeIfPresent([String].self, forKey: .expressionRotationPool) ?? []
        expressionRotationPool = Self.deduplicated(rawPool.compactMap(BubbleExpression.init(rawValue:)))
        decorations = try container.decodeIfPresent(BubbleDecorationLoadout.self, forKey: .decorations) ?? .none
        plusEntitlement = try container.decodeIfPresent(SyncedPlusEntitlement.self, forKey: .plusEntitlement)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    private static func deduplicated(_ pool: [BubbleExpression]) -> [BubbleExpression] {
        var seen = Set<BubbleExpression>()
        return pool.filter { seen.insert($0).inserted }
    }
}

public struct SyncedAnniversary: Codable, Sendable, Equatable {
    /// `nil` acts as an explicit cleared tombstone so clearing syncs across devices.
    public let date: CalendarDateValue?
    public let updatedAt: Date

    public init(date: CalendarDateValue?, updatedAt: Date) {
        self.date = date
        self.updatedAt = updatedAt
    }
}
