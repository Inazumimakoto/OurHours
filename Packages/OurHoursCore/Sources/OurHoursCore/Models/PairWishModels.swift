import Foundation
import OurHoursWidgetShared

public enum PairWishCategory: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case outing
    case gourmet
    case travel
    case home
    case seasonal
    case dream

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .outing: coreText("おでかけ", "出遊")
        case .gourmet: coreText("グルメ", "美食")
        case .travel: "旅行"
        case .home: coreText("おうち", "在家")
        case .seasonal: coreText("季節・イベント", "季節與活動")
        case .dream: coreText("いつか叶えたい", "有一天想實現的夢")
        }
    }

    public var symbolName: String {
        switch self {
        case .outing: "sparkles"
        case .gourmet: "fork.knife"
        case .travel: "airplane"
        case .home: "house.fill"
        case .seasonal: "sun.max.fill"
        case .dream: "star.fill"
        }
    }
}

public struct PairWishItem: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let pairID: UUID?
    public let title: String
    public let category: PairWishCategory
    public let isCompleted: Bool
    public let completedDayKey: String?
    public let linkedPhotoIDs: [UUID]
    public let linkedPhotoAddedAt: [UUID: Date]
    public let removedLinkedPhotoIDs: [UUID: Date]
    public let note: String?
    public let detailsUpdatedAt: Date?
    public let completionUpdatedAt: Date?
    public let authorRole: PeerRole?
    public let createdAt: Date
    public let updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case id
        case pairID
        case title
        case category
        case isCompleted
        case completedDayKey
        case linkedPhotoIDs
        case linkedPhotoAddedAt
        case removedLinkedPhotoIDs
        case note
        case detailsUpdatedAt
        case completionUpdatedAt
        case authorRole
        case createdAt
        case updatedAt
    }

    public init(
        id: UUID = UUID(),
        pairID: UUID? = nil,
        title: String,
        category: PairWishCategory = .outing,
        isCompleted: Bool = false,
        completedDayKey: String? = nil,
        linkedPhotoIDs: [UUID] = [],
        linkedPhotoAddedAt: [UUID: Date] = [:],
        removedLinkedPhotoIDs: [UUID: Date] = [:],
        note: String? = nil,
        detailsUpdatedAt: Date? = nil,
        completionUpdatedAt: Date? = nil,
        authorRole: PeerRole? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.pairID = pairID
        self.title = title
        self.category = category
        self.isCompleted = isCompleted
        self.completedDayKey = completedDayKey
        var seen = Set<UUID>()
        self.linkedPhotoIDs = linkedPhotoIDs.filter { seen.insert($0).inserted }
        self.linkedPhotoAddedAt = linkedPhotoAddedAt
        self.removedLinkedPhotoIDs = removedLinkedPhotoIDs
        self.note = note
        self.detailsUpdatedAt = detailsUpdatedAt
        self.completionUpdatedAt = completionUpdatedAt
        self.authorRole = authorRole
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        pairID = try container.decodeIfPresent(UUID.self, forKey: .pairID)
        title = try container.decode(String.self, forKey: .title)
        category = try container.decodeIfPresent(String.self, forKey: .category)
            .flatMap(PairWishCategory.init(rawValue:)) ?? .outing
        isCompleted = try container.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        completedDayKey = try container.decodeIfPresent(String.self, forKey: .completedDayKey)
        let rawPhotos = try container.decodeIfPresent([UUID].self, forKey: .linkedPhotoIDs) ?? []
        var seen = Set<UUID>()
        linkedPhotoIDs = rawPhotos.filter { seen.insert($0).inserted }
        linkedPhotoAddedAt = try container.decodeIfPresent([UUID: Date].self, forKey: .linkedPhotoAddedAt) ?? [:]
        removedLinkedPhotoIDs = try container.decodeIfPresent([UUID: Date].self, forKey: .removedLinkedPhotoIDs) ?? [:]
        note = try container.decodeIfPresent(String.self, forKey: .note)
        detailsUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .detailsUpdatedAt)
        completionUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .completionUpdatedAt)
        authorRole = try container.decodeIfPresent(PeerRole.self, forKey: .authorRole)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    public var effectiveDetailsUpdatedAt: Date {
        detailsUpdatedAt ?? updatedAt
    }

    public var effectiveCompletionUpdatedAt: Date {
        completionUpdatedAt ?? updatedAt
    }
}

public struct PairWishPreset: Sendable, Equatable, Identifiable {
    public let id: String
    public let category: PairWishCategory
    private let japaneseTitle: String
    private let traditionalChineseTitle: String

    public var title: String { coreText(japaneseTitle, traditionalChineseTitle) }

    public init(id: String, title: String, category: PairWishCategory) {
        self.init(id: id, title: title, traditionalChineseTitle: title, category: category)
    }

    fileprivate init(id: String, title: String, traditionalChineseTitle: String, category: PairWishCategory) {
        self.id = id
        self.japaneseTitle = title
        self.traditionalChineseTitle = traditionalChineseTitle
        self.category = category
    }

    /// Existing wishes contain the title chosen by either partner, not a preset ID.
    public func matchesTitle(in titles: Set<String>) -> Bool {
        titles.contains(japaneseTitle) || titles.contains(traditionalChineseTitle)
    }
}

public enum PairWishPresetCatalog {
    public static let presets: [PairWishPreset] = [
        // おでかけ
        PairWishPreset(id: "outing.aquarium", title: "夜の水族館に行く", traditionalChineseTitle: "晚上一起去水族館", category: .outing),
        PairWishPreset(id: "outing.picnic", title: "公園で手作りピクニック", traditionalChineseTitle: "帶著自製便當去公園野餐", category: .outing),
        PairWishPreset(id: "outing.sunrise", title: "早起きして海で朝日を見る", traditionalChineseTitle: "早起去海邊看日出", category: .outing),
        PairWishPreset(id: "outing.museum", title: "美術館で好きな絵を教え合う", traditionalChineseTitle: "去美術館，分享彼此最喜歡的畫", category: .outing),
        // グルメ
        PairWishPreset(id: "gourmet.cooking", title: "ふたりでゼロから餃子をつくる", traditionalChineseTitle: "一起從揉麵開始包餃子", category: .gourmet),
        PairWishPreset(id: "gourmet.morningCafe", title: "喫茶店でモーニングを食べる", traditionalChineseTitle: "去咖啡廳吃早餐", category: .gourmet),
        PairWishPreset(id: "gourmet.parfait", title: "夜パフェを食べに行く", traditionalChineseTitle: "晚上去吃聖代", category: .gourmet),
        PairWishPreset(id: "gourmet.localMarket", title: "市場で食べ歩きをする", traditionalChineseTitle: "逛市場，邊走邊吃", category: .gourmet),
        // 旅行
        PairWishPreset(id: "travel.onsen", title: "露天風呂付きの温泉旅館に泊まる", traditionalChineseTitle: "住一晚有露天風呂的溫泉旅館", category: .travel),
        PairWishPreset(id: "travel.mysteryTrain", title: "行ったことのない駅で降りてみる", traditionalChineseTitle: "在沒去過的車站下車看看", category: .travel),
        PairWishPreset(id: "travel.abroad", title: "ふたりで海外旅行に行く", traditionalChineseTitle: "一起出國旅行", category: .travel),
        PairWishPreset(id: "travel.drive", title: "海沿いをドライブする", traditionalChineseTitle: "沿著海岸開車兜風", category: .travel),
        // おうち
        PairWishPreset(id: "home.movieMarathon", title: "お菓子を買い込んで映画マラソン", traditionalChineseTitle: "買好零食，在家連看好幾部電影", category: .home),
        PairWishPreset(id: "home.photoAlbum", title: "お気に入りの写真を見返す夜", traditionalChineseTitle: "找個晚上一起重溫喜歡的照片", category: .home),
        PairWishPreset(id: "home.boardGame", title: "ボードゲームで本気対決", traditionalChineseTitle: "玩桌遊，認真一決勝負", category: .home),
        PairWishPreset(id: "home.nabe", title: "おうちで季節のお鍋を囲む", traditionalChineseTitle: "在家一起吃當季食材煮的火鍋", category: .home),
        // 季節・イベント
        PairWishPreset(id: "seasonal.sakura", title: "桜並木の下を並んで歩く", traditionalChineseTitle: "並肩走在櫻花樹下", category: .seasonal),
        PairWishPreset(id: "seasonal.fireworks", title: "浴衣を着て花火大会に行く", traditionalChineseTitle: "穿浴衣去看煙火大會", category: .seasonal),
        PairWishPreset(id: "seasonal.autumnLeaves", title: "紅葉を見に少し遠出する", traditionalChineseTitle: "來趟賞楓小旅行", category: .seasonal),
        PairWishPreset(id: "seasonal.illumination", title: "冬のイルミネーションを歩く", traditionalChineseTitle: "漫步在冬日燈海裡", category: .seasonal),
        // いつか叶えたい
        PairWishPreset(id: "dream.aurora", title: "本物のオーロラを一緒に見る", traditionalChineseTitle: "一起親眼看看極光", category: .dream),
        PairWishPreset(id: "dream.letter", title: "1年後のふたりに手紙を書く", traditionalChineseTitle: "寫封信給一年後的我們", category: .dream),
        PairWishPreset(id: "dream.starrySky", title: "満天の星の下で寝転ぶ", traditionalChineseTitle: "躺在滿天星斗下", category: .dream),
        PairWishPreset(id: "dream.matching", title: "おそろいのアクセサリーを選ぶ", traditionalChineseTitle: "一起挑選情侶飾品", category: .dream)
    ]
}
