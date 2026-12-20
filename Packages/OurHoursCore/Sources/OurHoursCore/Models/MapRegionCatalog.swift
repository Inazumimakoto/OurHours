import Foundation
import OurHoursWidgetShared

public enum JapanRegionGroup: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case hokkaidoTohoku
    case kanto
    case chubu
    case kinki
    case chugokuShikoku
    case kyushuOkinawa

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .hokkaidoTohoku: coreText("北海道・東北", "北海道、東北")
        case .kanto: coreText("関東", "關東")
        case .chubu: "中部"
        case .kinki: "近畿"
        case .chugokuShikoku: coreText("中国・四国", "中國、四國")
        case .kyushuOkinawa: coreText("九州・沖縄", "九州、沖繩")
        }
    }
}

public struct JapanPrefecture: Sendable, Equatable, Hashable, Identifiable {
    public let code: String
    // Keep the source names for address matching, even when the interface is Chinese.
    private let japaneseName: String
    private let japaneseShortName: String
    private let traditionalName: String
    private let traditionalShortName: String

    public var name: String { coreText(japaneseName, traditionalName) }
    public var shortName: String { coreText(japaneseShortName, traditionalShortName) }
    public let englishAliases: [String]
    public let cityHints: [String]
    public let regionGroup: JapanRegionGroup
    public let tileColumn: Int
    public let tileRow: Int
    public let centerCoordinate: GeoCoordinate

    public var id: String { code }

    public init(
        code: String,
        name: String,
        shortName: String,
        englishAliases: [String],
        cityHints: [String] = [],
        regionGroup: JapanRegionGroup,
        tileColumn: Int,
        tileRow: Int,
        centerCoordinate: GeoCoordinate
    ) {
        self.code = code
        self.japaneseName = name
        self.japaneseShortName = shortName
        self.traditionalName = Self.traditionalSpelling(name)
        self.traditionalShortName = Self.traditionalSpelling(shortName)
        self.englishAliases = englishAliases
        self.cityHints = cityHints
        self.regionGroup = regionGroup
        self.tileColumn = tileColumn
        self.tileRow = tileRow
        self.centerCoordinate = centerCoordinate
    }

    private static func traditionalSpelling(_ name: String) -> String {
        name.replacingOccurrences(of: "県", with: "縣")
            .replacingOccurrences(of: "栃木", with: "櫪木")
            .replacingOccurrences(of: "静岡", with: "靜岡")
            .replacingOccurrences(of: "広島", with: "廣島")
            .replacingOccurrences(of: "徳島", with: "德島")
            .replacingOccurrences(of: "鹿児島", with: "鹿兒島")
            .replacingOccurrences(of: "沖縄", with: "沖繩")
    }

    public static let tileGridColumns = 13
    public static let tileGridRows = 12

    public static let all: [JapanPrefecture] = [
        JapanPrefecture(code: "01", name: "北海道", shortName: "北海道", englishAliases: ["Hokkaido"], cityHints: ["札幌", "函館", "小樽", "旭川", "富良野", "ニセコ"], regionGroup: .hokkaidoTohoku, tileColumn: 12, tileRow: 0, centerCoordinate: GeoCoordinate(latitude: 43.0642, longitude: 141.3469)),
        JapanPrefecture(code: "02", name: "青森県", shortName: "青森", englishAliases: ["Aomori"], cityHints: ["青森市", "弘前", "八戸"], regionGroup: .hokkaidoTohoku, tileColumn: 11, tileRow: 2, centerCoordinate: GeoCoordinate(latitude: 40.8244, longitude: 140.7400)),
        JapanPrefecture(code: "03", name: "岩手県", shortName: "岩手", englishAliases: ["Iwate"], cityHints: ["盛岡", "平泉"], regionGroup: .hokkaidoTohoku, tileColumn: 12, tileRow: 3, centerCoordinate: GeoCoordinate(latitude: 39.7036, longitude: 141.1527)),
        JapanPrefecture(code: "04", name: "宮城県", shortName: "宮城", englishAliases: ["Miyagi"], cityHints: ["仙台", "松島"], regionGroup: .hokkaidoTohoku, tileColumn: 12, tileRow: 4, centerCoordinate: GeoCoordinate(latitude: 38.2688, longitude: 140.8721)),
        JapanPrefecture(code: "05", name: "秋田県", shortName: "秋田", englishAliases: ["Akita"], cityHints: ["秋田市", "角館"], regionGroup: .hokkaidoTohoku, tileColumn: 11, tileRow: 3, centerCoordinate: GeoCoordinate(latitude: 39.7186, longitude: 140.1024)),
        JapanPrefecture(code: "06", name: "山形県", shortName: "山形", englishAliases: ["Yamagata"], cityHints: ["山形市", "蔵王", "銀山"], regionGroup: .hokkaidoTohoku, tileColumn: 11, tileRow: 4, centerCoordinate: GeoCoordinate(latitude: 38.2404, longitude: 140.3633)),
        JapanPrefecture(code: "07", name: "福島県", shortName: "福島", englishAliases: ["Fukushima"], cityHints: ["福島市", "会津若松", "郡山"], regionGroup: .hokkaidoTohoku, tileColumn: 11, tileRow: 5, centerCoordinate: GeoCoordinate(latitude: 37.7503, longitude: 140.4676)),
        JapanPrefecture(code: "08", name: "茨城県", shortName: "茨城", englishAliases: ["Ibaraki"], cityHints: ["水戸", "つくば", "ひたちなか"], regionGroup: .kanto, tileColumn: 12, tileRow: 6, centerCoordinate: GeoCoordinate(latitude: 36.3418, longitude: 140.4468)),
        JapanPrefecture(code: "09", name: "栃木県", shortName: "栃木", englishAliases: ["Tochigi"], cityHints: ["宇都宮", "日光", "那須"], regionGroup: .kanto, tileColumn: 11, tileRow: 6, centerCoordinate: GeoCoordinate(latitude: 36.5657, longitude: 139.8836)),
        JapanPrefecture(code: "10", name: "群馬県", shortName: "群馬", englishAliases: ["Gunma"], cityHints: ["前橋", "高崎", "草津", "伊香保"], regionGroup: .kanto, tileColumn: 10, tileRow: 6, centerCoordinate: GeoCoordinate(latitude: 36.3912, longitude: 139.0608)),
        JapanPrefecture(code: "11", name: "埼玉県", shortName: "埼玉", englishAliases: ["Saitama"], cityHints: ["さいたま", "川越", "秩父", "大宮"], regionGroup: .kanto, tileColumn: 10, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 35.8570, longitude: 139.6489)),
        JapanPrefecture(code: "12", name: "千葉県", shortName: "千葉", englishAliases: ["Chiba"], cityHints: ["千葉市", "舞浜", "浦安", "成田", "木更津"], regionGroup: .kanto, tileColumn: 12, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 35.6046, longitude: 140.1233)),
        JapanPrefecture(code: "13", name: "東京都", shortName: "東京", englishAliases: ["Tokyo"], cityHints: ["東京", "浅草", "渋谷", "新宿", "池袋", "銀座", "六本木", "お台場", "上野", "表参道", "原宿"], regionGroup: .kanto, tileColumn: 11, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 35.6895, longitude: 139.6917)),
        JapanPrefecture(code: "14", name: "神奈川県", shortName: "神奈川", englishAliases: ["Kanagawa"], cityHints: ["横浜", "川崎", "鎌倉", "箱根", "江の島", "江ノ島", "みなとみらい", "湘南"], regionGroup: .kanto, tileColumn: 11, tileRow: 8, centerCoordinate: GeoCoordinate(latitude: 35.4478, longitude: 139.6425)),
        JapanPrefecture(code: "15", name: "新潟県", shortName: "新潟", englishAliases: ["Niigata"], cityHints: ["新潟市", "湯沢", "佐渡"], regionGroup: .chubu, tileColumn: 10, tileRow: 5, centerCoordinate: GeoCoordinate(latitude: 37.9026, longitude: 139.0232)),
        JapanPrefecture(code: "16", name: "富山県", shortName: "富山", englishAliases: ["Toyama"], cityHints: ["富山市", "黒部"], regionGroup: .chubu, tileColumn: 9, tileRow: 5, centerCoordinate: GeoCoordinate(latitude: 36.6953, longitude: 137.2113)),
        JapanPrefecture(code: "17", name: "石川県", shortName: "石川", englishAliases: ["Ishikawa"], cityHints: ["金沢", "能登", "加賀"], regionGroup: .chubu, tileColumn: 8, tileRow: 4, centerCoordinate: GeoCoordinate(latitude: 36.5947, longitude: 136.6256)),
        JapanPrefecture(code: "18", name: "福井県", shortName: "福井", englishAliases: ["Fukui"], cityHints: ["福井市", "敦賀", "東尋坊"], regionGroup: .chubu, tileColumn: 8, tileRow: 5, centerCoordinate: GeoCoordinate(latitude: 36.0652, longitude: 136.2216)),
        JapanPrefecture(code: "19", name: "山梨県", shortName: "山梨", englishAliases: ["Yamanashi"], cityHints: ["甲府", "河口湖", "富士吉田", "清里"], regionGroup: .chubu, tileColumn: 9, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 35.6642, longitude: 138.5684)),
        JapanPrefecture(code: "20", name: "長野県", shortName: "長野", englishAliases: ["Nagano"], cityHints: ["長野市", "軽井沢", "松本", "上高地", "白馬"], regionGroup: .chubu, tileColumn: 9, tileRow: 6, centerCoordinate: GeoCoordinate(latitude: 36.6513, longitude: 138.1810)),
        JapanPrefecture(code: "21", name: "岐阜県", shortName: "岐阜", englishAliases: ["Gifu"], cityHints: ["岐阜市", "高山", "白川郷", "下呂"], regionGroup: .chubu, tileColumn: 8, tileRow: 6, centerCoordinate: GeoCoordinate(latitude: 35.3912, longitude: 136.7223)),
        JapanPrefecture(code: "22", name: "静岡県", shortName: "静岡", englishAliases: ["Shizuoka"], cityHints: ["静岡市", "熱海", "伊豆", "浜松", "伊東", "修善寺"], regionGroup: .chubu, tileColumn: 9, tileRow: 8, centerCoordinate: GeoCoordinate(latitude: 34.9769, longitude: 138.3831)),
        JapanPrefecture(code: "23", name: "愛知県", shortName: "愛知", englishAliases: ["Aichi"], cityHints: ["名古屋", "豊橋", "犬山"], regionGroup: .chubu, tileColumn: 8, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 35.1802, longitude: 136.9066)),
        JapanPrefecture(code: "24", name: "三重県", shortName: "三重", englishAliases: ["Mie"], cityHints: ["津市", "伊勢", "鳥羽", "志摩", "長島"], regionGroup: .kinki, tileColumn: 7, tileRow: 8, centerCoordinate: GeoCoordinate(latitude: 34.7303, longitude: 136.5086)),
        JapanPrefecture(code: "25", name: "滋賀県", shortName: "滋賀", englishAliases: ["Shiga"], cityHints: ["大津", "彦根", "琵琶湖"], regionGroup: .kinki, tileColumn: 7, tileRow: 6, centerCoordinate: GeoCoordinate(latitude: 35.0045, longitude: 135.8686)),
        JapanPrefecture(code: "26", name: "京都府", shortName: "京都", englishAliases: ["Kyoto"], cityHints: ["京都", "嵐山", "祇園", "宇治", "天橋立"], regionGroup: .kinki, tileColumn: 6, tileRow: 6, centerCoordinate: GeoCoordinate(latitude: 35.0211, longitude: 135.7556)),
        JapanPrefecture(code: "27", name: "大阪府", shortName: "大阪", englishAliases: ["Osaka"], cityHints: ["大阪", "梅田", "難波", "道頓堀", "天王寺", "吹田"], regionGroup: .kinki, tileColumn: 6, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 34.6863, longitude: 135.5200)),
        JapanPrefecture(code: "28", name: "兵庫県", shortName: "兵庫", englishAliases: ["Hyogo"], cityHints: ["神戸", "姫路", "有馬", "城崎", "淡路島"], regionGroup: .kinki, tileColumn: 5, tileRow: 6, centerCoordinate: GeoCoordinate(latitude: 34.6913, longitude: 135.1830)),
        JapanPrefecture(code: "29", name: "奈良県", shortName: "奈良", englishAliases: ["Nara"], cityHints: ["奈良市", "吉野"], regionGroup: .kinki, tileColumn: 7, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 34.6851, longitude: 135.8327)),
        JapanPrefecture(code: "30", name: "和歌山県", shortName: "和歌山", englishAliases: ["Wakayama"], cityHints: ["和歌山市", "白浜", "熊野"], regionGroup: .kinki, tileColumn: 6, tileRow: 8, centerCoordinate: GeoCoordinate(latitude: 34.2260, longitude: 135.1675)),
        JapanPrefecture(code: "31", name: "鳥取県", shortName: "鳥取", englishAliases: ["Tottori"], cityHints: ["鳥取砂丘", "境港"], regionGroup: .chugokuShikoku, tileColumn: 4, tileRow: 6, centerCoordinate: GeoCoordinate(latitude: 35.5039, longitude: 134.2377)),
        JapanPrefecture(code: "32", name: "島根県", shortName: "島根", englishAliases: ["Shimane"], cityHints: ["松江", "出雲"], regionGroup: .chugokuShikoku, tileColumn: 3, tileRow: 6, centerCoordinate: GeoCoordinate(latitude: 35.4723, longitude: 133.0505)),
        JapanPrefecture(code: "33", name: "岡山県", shortName: "岡山", englishAliases: ["Okayama"], cityHints: ["岡山市", "倉敷"], regionGroup: .chugokuShikoku, tileColumn: 4, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 34.6618, longitude: 133.9344)),
        JapanPrefecture(code: "34", name: "広島県", shortName: "広島", englishAliases: ["Hiroshima"], cityHints: ["広島市", "宮島", "尾道", "福山"], regionGroup: .chugokuShikoku, tileColumn: 3, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 34.3966, longitude: 132.4596)),
        JapanPrefecture(code: "35", name: "山口県", shortName: "山口", englishAliases: ["Yamaguchi"], cityHints: ["下関", "萩", "角島"], regionGroup: .chugokuShikoku, tileColumn: 2, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 34.1861, longitude: 131.4705)),
        JapanPrefecture(code: "36", name: "徳島県", shortName: "徳島", englishAliases: ["Tokushima"], cityHints: ["徳島市", "鳴門"], regionGroup: .chugokuShikoku, tileColumn: 4, tileRow: 10, centerCoordinate: GeoCoordinate(latitude: 34.0658, longitude: 134.5593)),
        JapanPrefecture(code: "37", name: "香川県", shortName: "香川", englishAliases: ["Kagawa"], cityHints: ["高松", "小豆島", "直島"], regionGroup: .chugokuShikoku, tileColumn: 4, tileRow: 9, centerCoordinate: GeoCoordinate(latitude: 34.3401, longitude: 134.0434)),
        JapanPrefecture(code: "38", name: "愛媛県", shortName: "愛媛", englishAliases: ["Ehime"], cityHints: ["松山", "道後温泉", "しまなみ"], regionGroup: .chugokuShikoku, tileColumn: 3, tileRow: 9, centerCoordinate: GeoCoordinate(latitude: 33.8416, longitude: 132.7654)),
        JapanPrefecture(code: "39", name: "高知県", shortName: "高知", englishAliases: ["Kochi"], cityHints: ["高知市", "四万十"], regionGroup: .chugokuShikoku, tileColumn: 3, tileRow: 10, centerCoordinate: GeoCoordinate(latitude: 33.5597, longitude: 133.5311)),
        JapanPrefecture(code: "40", name: "福岡県", shortName: "福岡", englishAliases: ["Fukuoka"], cityHints: ["福岡", "博多", "天神", "北九州", "太宰府", "糸島"], regionGroup: .kyushuOkinawa, tileColumn: 1, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 33.6064, longitude: 130.4181)),
        JapanPrefecture(code: "41", name: "佐賀県", shortName: "佐賀", englishAliases: ["Saga"], cityHints: ["佐賀市", "唐津", "武雄", "嬉野"], regionGroup: .kyushuOkinawa, tileColumn: 0, tileRow: 7, centerCoordinate: GeoCoordinate(latitude: 33.2494, longitude: 130.2988)),
        JapanPrefecture(code: "42", name: "長崎県", shortName: "長崎", englishAliases: ["Nagasaki"], cityHints: ["長崎市", "佐世保", "ハウステンボス", "五島"], regionGroup: .kyushuOkinawa, tileColumn: 0, tileRow: 8, centerCoordinate: GeoCoordinate(latitude: 32.7448, longitude: 129.8737)),
        JapanPrefecture(code: "43", name: "熊本県", shortName: "熊本", englishAliases: ["Kumamoto"], cityHints: ["熊本市", "阿蘇", "黒川温泉", "天草"], regionGroup: .kyushuOkinawa, tileColumn: 1, tileRow: 8, centerCoordinate: GeoCoordinate(latitude: 32.7898, longitude: 130.7417)),
        JapanPrefecture(code: "44", name: "大分県", shortName: "大分", englishAliases: ["Oita"], cityHints: ["大分市", "別府", "由布院", "湯布院"], regionGroup: .kyushuOkinawa, tileColumn: 2, tileRow: 8, centerCoordinate: GeoCoordinate(latitude: 33.2382, longitude: 131.6126)),
        JapanPrefecture(code: "45", name: "宮崎県", shortName: "宮崎", englishAliases: ["Miyazaki"], cityHints: ["宮崎市", "高千穂", "青島"], regionGroup: .kyushuOkinawa, tileColumn: 2, tileRow: 9, centerCoordinate: GeoCoordinate(latitude: 31.9111, longitude: 131.4239)),
        JapanPrefecture(code: "46", name: "鹿児島県", shortName: "鹿児島", englishAliases: ["Kagoshima"], cityHints: ["鹿児島市", "指宿", "屋久島", "奄美", "霧島"], regionGroup: .kyushuOkinawa, tileColumn: 1, tileRow: 9, centerCoordinate: GeoCoordinate(latitude: 31.5602, longitude: 130.5581)),
        JapanPrefecture(code: "47", name: "沖縄県", shortName: "沖縄", englishAliases: ["Okinawa"], cityHints: ["沖縄", "那覇", "石垣", "宮古島", "恩納"], regionGroup: .kyushuOkinawa, tileColumn: 0, tileRow: 11, centerCoordinate: GeoCoordinate(latitude: 26.2124, longitude: 127.6809))
    ]

    public static let byCode: [String: JapanPrefecture] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.code, $0) }
    )

    public static func detect(fromAddressText text: String) -> JapanPrefecture? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // 1. Check Japanese and Traditional Chinese names first (ordered longest-first so e.g. 東京都 never hits 京都).
        let officialSorted = all.sorted { $0.japaneseName.count > $1.japaneseName.count }
        for pref in officialSorted {
            if trimmed.contains(pref.japaneseName) || trimmed.contains(pref.traditionalName) {
                return pref
            }
        }

        // 2. Check English prefecture names case-insensitively with word boundaries.
        let lower = trimmed.lowercased()
        for pref in all {
            for alias in pref.englishAliases {
                let pattern = "\\b\(NSRegularExpression.escapedPattern(for: alias.lowercased()))\\b"
                if lower.range(of: pattern, options: .regularExpression) != nil {
                    return pref
                }
            }
        }

        // 3. Fallback to distinctive city / landmark hints when official name is omitted.
        let hintMatches: [(pref: JapanPrefecture, hintLength: Int)] = all.flatMap { pref in
            pref.cityHints.compactMap { hint in
                guard trimmed.contains(hint) else { return nil }
                return (pref, hint.count)
            }
        }
        return hintMatches.max(by: { $0.hintLength < $1.hintLength })?.pref
    }
}

public enum WorldContinent: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case asia
    case europe
    case northAmerica
    case southAmerica
    case oceania
    case middleEastAfrica

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .asia: coreText("アジア", "亞洲")
        case .europe: coreText("ヨーロッパ", "歐洲")
        case .northAmerica: coreText("北米・中米", "北美洲、中美洲")
        case .southAmerica: coreText("南米", "南美洲")
        case .oceania: coreText("オセアニア", "大洋洲")
        case .middleEastAfrica: coreText("中東・アフリカ", "中東、非洲")
        }
    }

    public var symbolName: String {
        switch self {
        case .asia: "globe.asia.australia.fill"
        case .europe: "globe.europe.africa.fill"
        case .northAmerica, .southAmerica: "globe.americas.fill"
        case .oceania: "globe.asia.australia.fill"
        case .middleEastAfrica: "globe.europe.africa.fill"
        }
    }
}

public struct ResolvedPinRegion: Codable, Sendable, Equatable, Hashable {
    public let countryCode: String
    public let countryName: String
    public let prefectureCode: String?

    public init(countryCode: String, countryName: String, prefectureCode: String? = nil) {
        self.countryCode = countryCode.uppercased()
        self.countryName = countryName
        self.prefectureCode = prefectureCode
    }
}

public struct VisitedCountryEntry: Sendable, Equatable, Identifiable {
    public let id: String
    public let countryCode: String
    public let countryName: String
    public let flagEmoji: String
    public let continent: WorldContinent
    public let pinIDs: [String]
    public let dayCount: Int
    public let latestDayKey: String
    public let representativeCoordinate: GeoCoordinate
    public let representativePhotoID: UUID?
}

public struct VisitedPrefectureEntry: Sendable, Equatable, Identifiable {
    public let id: String
    public let prefecture: JapanPrefecture
    public let pinIDs: [String]
    public let dayCount: Int
    public let latestDayKey: String
    public let representativeCoordinate: GeoCoordinate
    public let representativePhotoID: UUID?
}

public struct MapConquestSummary: Sendable, Equatable {
    public static let totalJapanPrefectures = 47
    public static let totalWorldCountries = 195

    public let visitedPrefectures: [VisitedPrefectureEntry]
    public let visitedPrefectureByCode: [String: VisitedPrefectureEntry]
    public let visitedCountries: [VisitedCountryEntry]
    public let visitedPrefectureCount: Int
    public let visitedCountryCount: Int

    public init(
        visitedPrefectures: [VisitedPrefectureEntry] = [],
        visitedPrefectureByCode: [String: VisitedPrefectureEntry] = [:],
        visitedCountries: [VisitedCountryEntry] = []
    ) {
        self.visitedPrefectures = visitedPrefectures
        self.visitedPrefectureByCode = visitedPrefectureByCode
        self.visitedCountries = visitedCountries
        self.visitedPrefectureCount = visitedPrefectures.count
        self.visitedCountryCount = visitedCountries.count
    }

    public static let empty = MapConquestSummary()
}

public enum MapRegionCatalog {
    public static func coordinateCacheKey(for coordinate: GeoCoordinate) -> String {
        let latBucket = Int((coordinate.latitude * 100.0).rounded())
        let lonBucket = Int((coordinate.longitude * 100.0).rounded())
        return "\(latBucket)_\(lonBucket)"
    }

    public static func flagEmoji(forCountryCode code: String) -> String {
        let upper = code.uppercased()
        guard upper.count == 2 else { return "🌍" }
        var scalars = String.UnicodeScalarView()
        for scalar in upper.unicodeScalars {
            guard (65...90).contains(scalar.value),
                  let flagScalar = UnicodeScalar(127397 + scalar.value) else {
                return "🌍"
            }
            scalars.append(flagScalar)
        }
        return String(scalars)
    }

    public static func localizedJapaneseCountryName(forCountryCode code: String, fallback: String? = nil) -> String {
        countryName(forCountryCode: code, fallback: fallback, locale: Locale(identifier: "ja_JP"))
    }

    public static func localizedCountryName(forCountryCode code: String, fallback: String? = nil) -> String {
        countryName(forCountryCode: code, fallback: fallback, locale: Locale(identifier: coreText("ja_JP", "zh_Hant_TW")))
    }

    private static func countryName(forCountryCode code: String, fallback: String?, locale: Locale) -> String {
        let upper = code.uppercased()
        if let localized = locale.localizedString(forRegionCode: upper)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !localized.isEmpty {
            return localized
        }
        if let fallback, !fallback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return fallback
        }
        return upper
    }

    public static func continent(forCountryCode code: String) -> WorldContinent {
        let upper = code.uppercased()
        if asiaCodes.contains(upper) { return .asia }
        if europeCodes.contains(upper) { return .europe }
        if northAmericaCodes.contains(upper) { return .northAmerica }
        if southAmericaCodes.contains(upper) { return .southAmerica }
        if oceaniaCodes.contains(upper) { return .oceania }
        return .middleEastAfrica
    }

    public static func inferFromPinText(title: String, subtitle: String?) -> ResolvedPinRegion? {
        let combined = [subtitle, title]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        if let pref = JapanPrefecture.detect(fromAddressText: combined) {
            return ResolvedPinRegion(
                countryCode: "JP",
                countryName: "日本",
                prefectureCode: pref.code
            )
        }
        return nil
    }

    public static func summarize(
        pins: [MemoryMapPin],
        resolvedByCoordinateKey: [String: ResolvedPinRegion]
    ) -> MapConquestSummary {
        struct Accumulator {
            var pinIDs: [String] = []
            var dayKeys: Set<String> = []
            var latestDayKey: String = ""
            var firstCoordinate: GeoCoordinate?
            var firstPhotoID: UUID?
        }

        var prefAccum: [String: Accumulator] = [:]
        var countryAccum: [String: (name: String, accum: Accumulator)] = [:]

        for pin in pins {
            let key = coordinateCacheKey(for: pin.coordinate)
            let resolved = resolvedByCoordinateKey[key] ?? inferFromPinText(title: pin.title, subtitle: pin.subtitle)
            guard let resolved else { continue }

            let countryCode = resolved.countryCode.uppercased()
            let countryName = localizedCountryName(forCountryCode: countryCode, fallback: resolved.countryName)
            var cEntry = countryAccum[countryCode] ?? (name: countryName, accum: Accumulator())
            cEntry.accum.pinIDs.append(pin.id)
            cEntry.accum.dayKeys.insert(pin.dayKey)
            if pin.dayKey > cEntry.accum.latestDayKey {
                cEntry.accum.latestDayKey = pin.dayKey
            }
            if cEntry.accum.firstCoordinate == nil {
                cEntry.accum.firstCoordinate = pin.coordinate
            }
            if cEntry.accum.firstPhotoID == nil, let photo = pin.photoIDs.first {
                cEntry.accum.firstPhotoID = photo
            }
            countryAccum[countryCode] = cEntry

            let detectedPrefCode: String? = if let code = resolved.prefectureCode, JapanPrefecture.byCode[code] != nil {
                code
            } else if countryCode == "JP" {
                inferFromPinText(title: pin.title, subtitle: pin.subtitle)?.prefectureCode
            } else {
                nil
            }

            if let prefCode = detectedPrefCode {
                var pEntry = prefAccum[prefCode] ?? Accumulator()
                pEntry.pinIDs.append(pin.id)
                pEntry.dayKeys.insert(pin.dayKey)
                if pin.dayKey > pEntry.latestDayKey {
                    pEntry.latestDayKey = pin.dayKey
                }
                if pEntry.firstCoordinate == nil {
                    pEntry.firstCoordinate = pin.coordinate
                }
                if pEntry.firstPhotoID == nil, let photo = pin.photoIDs.first {
                    pEntry.firstPhotoID = photo
                }
                prefAccum[prefCode] = pEntry
            }
        }

        let visitedPrefectures: [VisitedPrefectureEntry] = prefAccum.compactMap { code, acc in
            guard let pref = JapanPrefecture.byCode[code], let coord = acc.firstCoordinate else { return nil }
            return VisitedPrefectureEntry(
                id: code,
                prefecture: pref,
                pinIDs: acc.pinIDs,
                dayCount: acc.dayKeys.count,
                latestDayKey: acc.latestDayKey,
                representativeCoordinate: coord,
                representativePhotoID: acc.firstPhotoID
            )
        }.sorted {
            if $0.latestDayKey != $1.latestDayKey { return $0.latestDayKey > $1.latestDayKey }
            return $0.prefecture.code < $1.prefecture.code
        }

        let prefByCode = Dictionary(uniqueKeysWithValues: visitedPrefectures.map { ($0.prefecture.code, $0) })

        let visitedCountries: [VisitedCountryEntry] = countryAccum.compactMap { code, pair in
            guard let coord = pair.accum.firstCoordinate else { return nil }
            return VisitedCountryEntry(
                id: code,
                countryCode: code,
                countryName: pair.name,
                flagEmoji: flagEmoji(forCountryCode: code),
                continent: continent(forCountryCode: code),
                pinIDs: pair.accum.pinIDs,
                dayCount: pair.accum.dayKeys.count,
                latestDayKey: pair.accum.latestDayKey,
                representativeCoordinate: coord,
                representativePhotoID: pair.accum.firstPhotoID
            )
        }.sorted {
            if $0.latestDayKey != $1.latestDayKey { return $0.latestDayKey > $1.latestDayKey }
            return $0.countryCode < $1.countryCode
        }

        return MapConquestSummary(
            visitedPrefectures: visitedPrefectures,
            visitedPrefectureByCode: prefByCode,
            visitedCountries: visitedCountries
        )
    }

    private static let asiaCodes: Set<String> = [
        "JP", "KR", "TW", "HK", "MO", "CN", "TH", "VN", "SG", "MY", "ID", "PH",
        "IN", "LK", "NP", "KH", "LA", "MM", "BN", "MN", "KZ", "UZ", "MV", "BT", "TL", "KP", "BD", "PK"
    ]
    private static let europeCodes: Set<String> = [
        "FR", "IT", "GB", "DE", "ES", "PT", "CH", "AT", "NL", "BE", "LU", "IE",
        "DK", "SE", "NO", "FI", "IS", "PL", "CZ", "HU", "GR", "HR", "SI", "SK",
        "EE", "LV", "LT", "RO", "BG", "RS", "ME", "BA", "MK", "AL", "MT", "CY",
        "MC", "AD", "LI", "SM", "VA", "UA", "MD", "BY", "GE", "AM", "AZ"
    ]
    private static let northAmericaCodes: Set<String> = [
        "US", "CA", "MX", "CR", "PA", "GT", "BZ", "HN", "SV", "NI", "CU", "JM",
        "DO", "PR", "BS", "BB", "TT", "LC", "AG", "GD", "DM", "VC", "KN", "HT"
    ]
    private static let southAmericaCodes: Set<String> = [
        "BR", "AR", "CL", "PE", "CO", "EC", "BO", "UY", "PY", "VE", "GY", "SR", "GF"
    ]
    private static let oceaniaCodes: Set<String> = [
        "AU", "NZ", "FJ", "PG", "WS", "TO", "VU", "SB", "NC", "PF", "GU", "MP", "PW", "FM"
    ]
}
