import Foundation
import OurHoursWidgetShared

public enum PairMissionCategory: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case time
    case memories
    case travel
    case wishes

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .time: coreText("ふたりの時間", "兩人時光")
        case .memories: coreText("思い出・写真", "回憶與照片")
        case .travel: coreText("旅・マップ", "旅行與地圖")
        case .wishes: coreText("やりたいこと", "願望清單")
        }
    }

    public var symbolName: String {
        switch self {
        case .time: "clock.fill"
        case .memories: "photo.on.rectangle.angled"
        case .travel: "map.fill"
        case .wishes: "star.fill"
        }
    }
}

public enum PairMissionMetric: Sendable, Equatable, Hashable {
    case metDays
    case cumulativeHours
    case overnightCount
    case longestSessionHours
    case maxConsecutiveMetDays
    case photoCount
    case bothAuthoredPhotoDays
    case memoDays
    case mapPinCount
    case planCount
    case visitedPrefectures
    case visitedCountries
    case completedWishCount
    case photoLinkedWishCount
}

public struct PairMissionDefinition: Sendable, Equatable, Identifiable {
    public let id: String
    public let category: PairMissionCategory
    public let title: String
    public let subtitle: String
    public let symbolName: String
    public let targetValue: Int
    public let unitLabel: String
    public let metric: PairMissionMetric

    public init(
        id: String,
        category: PairMissionCategory,
        title: String,
        subtitle: String,
        symbolName: String,
        targetValue: Int,
        unitLabel: String,
        metric: PairMissionMetric
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.targetValue = targetValue
        self.unitLabel = unitLabel
        self.metric = metric
    }
}

public struct PairMissionInput: Sendable, Equatable {
    public let metDays: Int
    public let cumulativeHours: Int
    public let overnightCount: Int
    public let longestSessionHours: Int
    public let maxConsecutiveMetDays: Int
    public let photoCount: Int
    public let bothAuthoredPhotoDays: Int
    public let memoDays: Int
    public let mapPinCount: Int
    public let planCount: Int
    public let visitedPrefectures: Int
    public let visitedCountries: Int
    public let completedWishCount: Int
    public let photoLinkedWishCount: Int

    public init(
        metDays: Int = 0,
        cumulativeHours: Int = 0,
        overnightCount: Int = 0,
        longestSessionHours: Int = 0,
        maxConsecutiveMetDays: Int = 0,
        photoCount: Int = 0,
        bothAuthoredPhotoDays: Int = 0,
        memoDays: Int = 0,
        mapPinCount: Int = 0,
        planCount: Int = 0,
        visitedPrefectures: Int = 0,
        visitedCountries: Int = 0,
        completedWishCount: Int = 0,
        photoLinkedWishCount: Int = 0
    ) {
        self.metDays = max(0, metDays)
        self.cumulativeHours = max(0, cumulativeHours)
        self.overnightCount = max(0, overnightCount)
        self.longestSessionHours = max(0, longestSessionHours)
        self.maxConsecutiveMetDays = max(0, maxConsecutiveMetDays)
        self.photoCount = max(0, photoCount)
        self.bothAuthoredPhotoDays = max(0, bothAuthoredPhotoDays)
        self.memoDays = max(0, memoDays)
        self.mapPinCount = max(0, mapPinCount)
        self.planCount = max(0, planCount)
        self.visitedPrefectures = max(0, visitedPrefectures)
        self.visitedCountries = max(0, visitedCountries)
        self.completedWishCount = max(0, completedWishCount)
        self.photoLinkedWishCount = max(0, photoLinkedWishCount)
    }

    public func value(for metric: PairMissionMetric) -> Int {
        switch metric {
        case .metDays: metDays
        case .cumulativeHours: cumulativeHours
        case .overnightCount: overnightCount
        case .longestSessionHours: longestSessionHours
        case .maxConsecutiveMetDays: maxConsecutiveMetDays
        case .photoCount: photoCount
        case .bothAuthoredPhotoDays: bothAuthoredPhotoDays
        case .memoDays: memoDays
        case .mapPinCount: mapPinCount
        case .planCount: planCount
        case .visitedPrefectures: visitedPrefectures
        case .visitedCountries: visitedCountries
        case .completedWishCount: completedWishCount
        case .photoLinkedWishCount: photoLinkedWishCount
        }
    }
}

public struct PairMissionProgress: Sendable, Equatable, Identifiable {
    public var id: String { definition.id }
    public let definition: PairMissionDefinition
    public let currentValue: Int
    public let isCompleted: Bool
    public let fraction: Double

    public init(definition: PairMissionDefinition, currentValue: Int) {
        self.definition = definition
        self.currentValue = max(0, currentValue)
        let target = max(1, definition.targetValue)
        self.isCompleted = self.currentValue >= target
        self.fraction = min(1.0, Double(self.currentValue) / Double(target))
    }

    public var progressText: String {
        let clamped = min(currentValue, definition.targetValue)
        return "\(clamped) / \(definition.targetValue)\(definition.unitLabel)"
    }
}

public enum PairMissionCatalog {
    public static let all: [PairMissionDefinition] = [
        // Time
        PairMissionDefinition(id: "time.met1", category: .time, title: coreText("はじまりの日", "故事的起點"), subtitle: coreText("ふたりで会った日を1日記録する", "記錄你們見面的一天"), symbolName: "sun.min.fill", targetValue: 1, unitLabel: coreText("日", "天"), metric: .metDays),
        PairMissionDefinition(id: "time.met10", category: .time, title: coreText("かさねる日々", "日復一日"), subtitle: coreText("会った日の合計が10日になる", "累計見面 10 天"), symbolName: "calendar.badge.checkmark", targetValue: 10, unitLabel: coreText("日", "天"), metric: .metDays),
        PairMissionDefinition(id: "time.met50", category: .time, title: coreText("50日のあしあと", "50 天的足跡"), subtitle: coreText("会った日の合計が50日になる", "累計見面 50 天"), symbolName: "sparkles", targetValue: 50, unitLabel: coreText("日", "天"), metric: .metDays),
        PairMissionDefinition(id: "time.met100", category: .time, title: coreText("100日の約束", "100 天的約定"), subtitle: coreText("会った日の合計が100日になる", "累計見面 100 天"), symbolName: "crown.fill", targetValue: 100, unitLabel: coreText("日", "天"), metric: .metDays),
        PairMissionDefinition(id: "time.hours24", category: .time, title: coreText("丸1日いっしょ", "整整一天"), subtitle: coreText("一緒にいた累計が24時間を超える", "累計相處 24 小時"), symbolName: "clock.fill", targetValue: 24, unitLabel: coreText("時間", "小時"), metric: .cumulativeHours),
        PairMissionDefinition(id: "time.hours100", category: .time, title: coreText("100時間のきせき", "100 小時的軌跡"), subtitle: coreText("一緒にいた累計が100時間を超える", "累計相處 100 小時"), symbolName: "hourglass.circle.fill", targetValue: 100, unitLabel: coreText("時間", "小時"), metric: .cumulativeHours),
        PairMissionDefinition(id: "time.hours500", category: .time, title: coreText("500時間のパートナー", "相伴 500 小時"), subtitle: coreText("一緒にいた累計が500時間を超える", "累計相處 500 小時"), symbolName: "heart.circle.fill", targetValue: 500, unitLabel: coreText("時間", "小時"), metric: .cumulativeHours),
        PairMissionDefinition(id: "time.overnight1", category: .time, title: coreText("はじめてのお泊まり", "第一次一起過夜"), subtitle: coreText("日付をまたいで一緒に過ごす", "一起度過午夜，迎接新的一天"), symbolName: "moon.stars.fill", targetValue: 1, unitLabel: coreText("回", "次"), metric: .overnightCount),
        PairMissionDefinition(id: "time.overnight10", category: .time, title: coreText("おやすみとおはよう", "晚安，早安"), subtitle: coreText("日付跨ぎを10回記録する", "記錄 10 次跨夜相處"), symbolName: "bed.double.fill", targetValue: 10, unitLabel: coreText("回", "次"), metric: .overnightCount),
        PairMissionDefinition(id: "time.streak3", category: .time, title: coreText("3日連続いっしょ", "連續相伴 3 天"), subtitle: coreText("3日続けて同じ空間で過ごす", "連續 3 天在一起"), symbolName: "flame.fill", targetValue: 3, unitLabel: coreText("日", "天"), metric: .maxConsecutiveMetDays),
        PairMissionDefinition(id: "time.long12", category: .time, title: coreText("とけあう1日", "形影不離的一天"), subtitle: coreText("1回の出会いで12時間以上一緒にいる", "單次相處至少 12 小時"), symbolName: "infinity", targetValue: 12, unitLabel: coreText("時間", "小時"), metric: .longestSessionHours),

        // Memories
        PairMissionDefinition(id: "memories.photo1", category: .memories, title: coreText("最初のアルバム", "第一本相簿"), subtitle: coreText("写真または動画を1件残す", "留下一張照片或一段影片"), symbolName: "photo.fill", targetValue: 1, unitLabel: coreText("件", "項"), metric: .photoCount),
        PairMissionDefinition(id: "memories.photo30", category: .memories, title: coreText("思い出コレクション", "回憶收藏家"), subtitle: coreText("写真・動画を30件ためる", "相片和影片累計達 30 項"), symbolName: "photo.stack.fill", targetValue: 30, unitLabel: coreText("件", "項"), metric: .photoCount),
        PairMissionDefinition(id: "memories.bothPhotos", category: .memories, title: coreText("ふたりの視点", "兩人的視角"), subtitle: coreText("同じ日にふたりとも写真を追加する", "兩人在同一天各自新增照片"), symbolName: "person.2.crop.square.stack.fill", targetValue: 1, unitLabel: coreText("日", "天"), metric: .bothAuthoredPhotoDays),
        PairMissionDefinition(id: "memories.memo10", category: .memories, title: coreText("ふたりの日記帳", "我們的日記"), subtitle: coreText("10日分のメモを残す", "留下 10 天的筆記"), symbolName: "square.and.pencil", targetValue: 10, unitLabel: coreText("日", "天"), metric: .memoDays),

        // Travel & Map
        PairMissionDefinition(id: "travel.pin1", category: .travel, title: coreText("地図の1歩目", "地圖上的第一步"), subtitle: coreText("思い出マップに最初のスポットを残す", "在回憶地圖上留下第一個地點"), symbolName: "mappin.and.ellipse", targetValue: 1, unitLabel: coreText("か所", "處"), metric: .mapPinCount),
        PairMissionDefinition(id: "travel.plan1", category: .travel, title: coreText("はじめての計画", "第一次規劃"), subtitle: coreText("予定または旅行を1件つくる", "新增一項行程或一趟旅行"), symbolName: "airplane", targetValue: 1, unitLabel: coreText("件", "項"), metric: .planCount),
        PairMissionDefinition(id: "travel.pref3", category: .travel, title: coreText("旅の入り口", "旅程的起點"), subtitle: coreText("日本3都道府県に思い出を残す", "在日本 3 個都道府縣留下回憶"), symbolName: "map.fill", targetValue: 3, unitLabel: coreText("都道府県", "個都道府縣"), metric: .visitedPrefectures),
        PairMissionDefinition(id: "travel.pref10", category: .travel, title: coreText("日本めぐりマスター", "日本旅遊達人"), subtitle: coreText("日本10都道府県に思い出を残す", "在日本 10 個都道府縣留下回憶"), symbolName: "flag.2.crossed.fill", targetValue: 10, unitLabel: coreText("都道府県", "個都道府縣"), metric: .visitedPrefectures),
        PairMissionDefinition(id: "travel.world2", category: .travel, title: coreText("パスポートの思い出", "護照裡的回憶"), subtitle: coreText("2カ国以上のスポットをマップに記録する", "在地圖上記錄至少 2 個國家的地點"), symbolName: "globe.asia.australia.fill", targetValue: 2, unitLabel: coreText("カ国", "個國家"), metric: .visitedCountries),

        // Wishes
        PairMissionDefinition(id: "wishes.done1", category: .wishes, title: coreText("はじめての達成", "第一個願望成真"), subtitle: coreText("やりたいことリストを1つ叶える", "實現清單上的 1 個願望"), symbolName: "checkmark.seal.fill", targetValue: 1, unitLabel: "個", metric: .completedWishCount),
        PairMissionDefinition(id: "wishes.done10", category: .wishes, title: coreText("叶えた物語", "夢想成真的故事"), subtitle: coreText("やりたいことリストを10個叶える", "實現清單上的 10 個願望"), symbolName: "star.circle.fill", targetValue: 10, unitLabel: "個", metric: .completedWishCount),
        PairMissionDefinition(id: "wishes.photo3", category: .wishes, title: coreText("写真の証拠つき", "有照片為證"), subtitle: coreText("写真付きでやりたいことを3個達成する", "實現 3 個願望，並為每個願望附上照片"), symbolName: "camera.badge.ellipsis", targetValue: 3, unitLabel: "個", metric: .photoLinkedWishCount)
    ]

    private static let definitionsByID: [String: PairMissionDefinition] = Dictionary(
        uniqueKeysWithValues: all.map { ($0.id, $0) }
    )

    public static func definition(for id: String) -> PairMissionDefinition? {
        definitionsByID[id]
    }
}

public enum PairMissionEvaluator {
    public static func buildInput(
        resolvedEncounters: [ResolvedEncounter],
        journal: JournalSnapshot,
        pairID: UUID?,
        mapPinCount: Int,
        visitedPrefectureCount: Int,
        visitedCountryCount: Int,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> PairMissionInput {
        let validEncounters = resolvedEncounters.filter { $0.status != .unknownEnd }
        var dayStarts: Set<Date> = []
        var totalSeconds: TimeInterval = 0
        var maxSessionSeconds: TimeInterval = 0
        var overnightCount = 0

        for encounter in validEncounters {
            let start = encounter.startedAt
            let effectiveEnd: Date
            if let end = encounter.endedAt {
                effectiveEnd = max(start, end)
            } else if encounter.status == .active {
                effectiveEnd = max(start, now)
            } else {
                effectiveEnd = start
            }

            let dur = effectiveEnd.timeIntervalSince(start)
            totalSeconds += dur
            if dur > maxSessionSeconds {
                maxSessionSeconds = dur
            }

            let startDay = calendar.startOfDay(for: start)
            let endDay = calendar.startOfDay(for: effectiveEnd)
            if endDay > startDay {
                overnightCount += 1
            }

            var cursor = startDay
            var guardCount = 0
            while cursor <= endDay && guardCount < 4000 {
                dayStarts.insert(cursor)
                guard let next = calendar.date(byAdding: .day, value: 1, to: cursor) else { break }
                cursor = next
                guardCount += 1
            }
        }

        let sortedDays = dayStarts.sorted()
        var longestStreak = 0
        var currentStreak = 0
        var previousDay: Date?
        for day in sortedDays {
            if let prev = previousDay,
               let nextExpected = calendar.date(byAdding: .day, value: 1, to: prev),
               calendar.isDate(day, inSameDayAs: nextExpected) {
                currentStreak += 1
            } else {
                currentStreak = 1
            }
            if currentStreak > longestStreak {
                longestStreak = currentStreak
            }
            previousDay = day
        }

        let scopedPhotos = journal.dayPhotos.filter { pairID == nil || $0.pairID == nil || $0.pairID == pairID }
        let existingPhotoIDs = Set(scopedPhotos.map(\.id))

        var authorsByDay: [String: Set<PeerRole>] = [:]
        for photo in scopedPhotos {
            guard let role = photo.authorRole else { continue }
            authorsByDay[photo.dayKey, default: []].insert(role)
        }
        let bothAuthoredDays = authorsByDay.values.count { $0.contains(.partnerA) && $0.contains(.partnerB) }

        var nonEmptyMemoDays: Set<String> = []
        for (dayKey, memo) in journal.dailyMemos where pairID == nil || memo.pairID == nil || memo.pairID == pairID {
            if !memo.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                nonEmptyMemoDays.insert(dayKey)
            }
        }
        for memo in journal.roleDailyMemos.values where pairID == nil || memo.pairID == nil || memo.pairID == pairID {
            if !memo.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                nonEmptyMemoDays.insert(memo.dayKey)
            }
        }

        let scopedPlans = journal.planEvents.filter { pairID == nil || $0.pairID == nil || $0.pairID == pairID }
        let scopedWishes = journal.wishItems.filter { pairID == nil || $0.pairID == nil || $0.pairID == pairID }
        let completedWishes = scopedWishes.filter(\.isCompleted)
        let photoLinkedWishes = completedWishes.count { wish in
            wish.linkedPhotoIDs.contains { existingPhotoIDs.contains($0) }
        }

        return PairMissionInput(
            metDays: sortedDays.count,
            cumulativeHours: Int(floor(totalSeconds / 3600.0)),
            overnightCount: overnightCount,
            longestSessionHours: Int(floor(maxSessionSeconds / 3600.0)),
            maxConsecutiveMetDays: longestStreak,
            photoCount: scopedPhotos.count,
            bothAuthoredPhotoDays: bothAuthoredDays,
            memoDays: nonEmptyMemoDays.count,
            mapPinCount: mapPinCount,
            planCount: scopedPlans.count,
            visitedPrefectures: visitedPrefectureCount,
            visitedCountries: visitedCountryCount,
            completedWishCount: completedWishes.count,
            photoLinkedWishCount: photoLinkedWishes
        )
    }

    public static func evaluate(input: PairMissionInput) -> [PairMissionProgress] {
        PairMissionCatalog.all.map { def in
            PairMissionProgress(definition: def, currentValue: input.value(for: def.metric))
        }
    }
}
