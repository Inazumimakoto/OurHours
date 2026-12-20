import Foundation
import OurHoursWidgetShared

public enum HomeDecorSlotCategory: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case aura
    case skyMotif
    case particle
    case titleBadge

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .aura: coreText("オーラ", "光環")
        case .skyMotif: coreText("空の飾り", "天空裝飾")
        case .particle: coreText("パーティクル", "飄落特效")
        case .titleBadge: coreText("称号バッジ", "稱號徽章")
        }
    }

    public var symbolName: String {
        switch self {
        case .aura: "sparkles"
        case .skyMotif: "cloud.sun.fill"
        case .particle: "sparkle"
        case .titleBadge: "rosette"
        }
    }
}

public enum HomeAuraDecor: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case stardustRing
    case moonlitGlow
    case heartOrbit
    case rainbowHalo
    case auroraVeil
    case goldenCrownRing
    case celestialHalo

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .stardustRing: coreText("星くずリング", "星塵光環")
        case .moonlitGlow: coreText("月あかりオーラ", "月光暈")
        case .heartOrbit: coreText("ハート軌道", "愛心軌道")
        case .rainbowHalo: coreText("虹色シャボン輪", "彩虹泡泡圈")
        case .auroraVeil: coreText("オーロラヴェール", "極光薄紗")
        case .goldenCrownRing: coreText("ゴールド光環", "金色光環")
        case .celestialHalo: coreText("セレスティアル光輪", "星空光環")
        }
    }
}

public enum HomeSkyMotifDecor: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case pastelGarland
    case moonStarMobile
    case paperPlaneTrail
    case polaroidFloat
    case hotAirBalloon
    case worldLanterns
    case shootingStarArc

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .pastelGarland: coreText("パステルガーランド", "粉彩旗串")
        case .moonStarMobile: coreText("月と星のモビール", "星月吊飾")
        case .paperPlaneTrail: coreText("紙飛行機と航跡", "紙飛機航跡")
        case .polaroidFloat: coreText("浮かぶミニチェキ", "漂浮的拍立得")
        case .hotAirBalloon: coreText("ふたりの気球", "雙人熱氣球")
        case .worldLanterns: coreText("旅の星ランタン", "旅途星燈")
        case .shootingStarArc: coreText("ながれ星のアーチ", "流星拱門")
        }
    }
}

public enum HomeParticleDecor: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case twinkleStars
    case floatingHearts
    case sakuraPetals
    case diarySparkles
    case miniAirplanes
    case prismConfetti
    case diamondSparkles

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .twinkleStars: coreText("きらきら星くず", "閃爍星塵")
        case .floatingHearts: coreText("ふわふわハート", "飄浮愛心")
        case .sakuraPetals: coreText("舞う花びら", "紛飛花瓣")
        case .diarySparkles: coreText("光の粒しずく", "晶瑩光滴")
        case .miniAirplanes: coreText("小さな紙飛行機", "迷你紙飛機")
        case .prismConfetti: coreText("プリズム紙吹雪", "稜鏡彩紙")
        case .diamondSparkles: coreText("ダイヤモンドダスト", "鑽石星塵")
        }
    }
}

public enum HomeMilestoneRank: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case spark
    case harmony
    case voyager
    case legend

    public var id: String { rawValue }

    public var requiredCount: Int {
        switch self {
        case .spark: 3
        case .harmony: 8
        case .voyager: 15
        case .legend: 23
        }
    }

    public var title: String {
        switch self {
        case .spark: coreText("はじまりのふたり", "初識的我們")
        case .harmony: coreText("かさねるパートナー", "默契搭檔")
        case .voyager: coreText("思い出トラベラー", "回憶旅人")
        case .legend: coreText("ふたりマスター", "戀愛達人")
        }
    }

    public var symbolName: String {
        switch self {
        case .spark: "sparkles"
        case .harmony: "heart.circle.fill"
        case .voyager: "star.circle.fill"
        case .legend: "crown.fill"
        }
    }
}

public enum HomeTitleBadge: Codable, Sendable, Equatable, Hashable, Identifiable {
    case none
    case milestone(HomeMilestoneRank)
    case mission(String)

    public var id: String {
        switch self {
        case .none: "none"
        case let .milestone(rank): "milestone:\(rank.rawValue)"
        case let .mission(id): "mission:\(id)"
        }
    }

    public var displayTitle: String {
        switch self {
        case .none: coreText("なし", "無")
        case let .milestone(rank): rank.title
        case let .mission(id): PairMissionCatalog.definition(for: id)?.title ?? coreText("称号", "稱號")
        }
    }

    public var symbolName: String {
        switch self {
        case .none: "rosette"
        case let .milestone(rank): rank.symbolName
        case let .mission(id): PairMissionCatalog.definition(for: id)?.symbolName ?? "trophy.fill"
        }
    }

    public var isNone: Bool {
        if case .none = self { return true }
        return false
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "none"
        if raw == "none" {
            self = .none
        } else if raw.hasPrefix("milestone:") {
            let suffix = String(raw.dropFirst("milestone:".count))
            if let rank = HomeMilestoneRank(rawValue: suffix) {
                self = .milestone(rank)
            } else {
                self = .none
            }
        } else if raw.hasPrefix("mission:") {
            let missionID = String(raw.dropFirst("mission:".count))
            if PairMissionCatalog.definition(for: missionID) != nil {
                self = .mission(missionID)
            } else {
                self = .none
            }
        } else {
            self = .none
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(id)
    }
}

/// Locally stored per-device Home screen decoration loadout (combining all 4 independent slots).
public struct HomeDecorLoadout: Codable, Sendable, Equatable, Hashable {
    public var aura: HomeAuraDecor
    public var skyMotif: HomeSkyMotifDecor
    public var particle: HomeParticleDecor
    public var titleBadge: HomeTitleBadge

    public static let none = HomeDecorLoadout()

    private enum CodingKeys: String, CodingKey {
        case aura
        case skyMotif
        case particle
        case titleBadge
    }

    public init(
        aura: HomeAuraDecor = .none,
        skyMotif: HomeSkyMotifDecor = .none,
        particle: HomeParticleDecor = .none,
        titleBadge: HomeTitleBadge = .none
    ) {
        self.aura = aura
        self.skyMotif = skyMotif
        self.particle = particle
        self.titleBadge = titleBadge
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        aura = (try? container.decodeIfPresent(String.self, forKey: .aura))
            .flatMap(HomeAuraDecor.init(rawValue:)) ?? .none
        skyMotif = (try? container.decodeIfPresent(String.self, forKey: .skyMotif))
            .flatMap(HomeSkyMotifDecor.init(rawValue:)) ?? .none
        particle = (try? container.decodeIfPresent(String.self, forKey: .particle))
            .flatMap(HomeParticleDecor.init(rawValue:)) ?? .none
        titleBadge = (try? container.decodeIfPresent(HomeTitleBadge.self, forKey: .titleBadge)) ?? .none
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(aura.rawValue, forKey: .aura)
        try container.encode(skyMotif.rawValue, forKey: .skyMotif)
        try container.encode(particle.rawValue, forKey: .particle)
        try container.encode(titleBadge, forKey: .titleBadge)
    }

    public var isEmpty: Bool {
        aura == .none && skyMotif == .none && particle == .none && titleBadge.isNone
    }

    public var activeSlotCount: Int {
        (aura == .none ? 0 : 1)
            + (skyMotif == .none ? 0 : 1)
            + (particle == .none ? 0 : 1)
            + (titleBadge.isNone ? 0 : 1)
    }

    public mutating func apply(_ payload: HomeDecorPayload) {
        switch payload {
        case let .aura(value): aura = value
        case let .skyMotif(value): skyMotif = value
        case let .particle(value): particle = value
        case let .titleBadge(value): titleBadge = value
        }
    }
}

public enum HomeDecorUnlockRequirement: Sendable, Equatable, Hashable {
    case starter
    case mission(String)
    case completedMissionCount(Int)
    case plus

    public var isPlus: Bool {
        if case .plus = self { return true }
        return false
    }

    public var requirementLabel: String {
        switch self {
        case .starter: coreText("最初から", "預設")
        case let .mission(id):
            PairMissionCatalog.definition(for: id).map { coreText("ミッション「\($0.title)」", "任務「\($0.title)」") } ?? coreText("ミッション達成", "完成任務")
        case let .completedMissionCount(count):
            coreText("ミッション \(count)個達成", "完成 \(count) 個任務")
        case .plus: "Plus 限定"
        }
    }

    public var hintText: String {
        switch self {
        case .starter:
            return coreText("最初から使えます", "一開始就能使用")
        case let .mission(id):
            if let def = PairMissionCatalog.definition(for: id) {
                return coreText("ミッション「\(def.title)」(\(def.subtitle))を達成すると解放されます", "完成「\(def.title)」任務（\(def.subtitle)）即可解鎖")
            }
            return coreText("対象ミッションを達成すると解放されます", "完成指定任務即可解鎖")
        case let .completedMissionCount(count):
            return coreText("ミッションを合計 \(count)個達成すると解放されます", "累計完成 \(count) 個任務即可解鎖")
        case .plus:
            return coreText("OurHours Plus 限定のホーム飾りです", "這是 OurHours Plus 專屬首頁裝飾")
        }
    }
}

public enum HomeDecorPayload: Sendable, Equatable, Hashable {
    case aura(HomeAuraDecor)
    case skyMotif(HomeSkyMotifDecor)
    case particle(HomeParticleDecor)
    case titleBadge(HomeTitleBadge)

    public var isNoneSlot: Bool {
        switch self {
        case let .aura(v): v == .none
        case let .skyMotif(v): v == .none
        case let .particle(v): v == .none
        case let .titleBadge(v): v.isNone
        }
    }
}

public struct HomeDecorUnlockItem: Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let category: HomeDecorSlotCategory
    public let title: String
    public let symbolName: String
    public let requirement: HomeDecorUnlockRequirement
    public let payload: HomeDecorPayload

    public init(
        id: String,
        category: HomeDecorSlotCategory,
        title: String,
        symbolName: String,
        requirement: HomeDecorUnlockRequirement,
        payload: HomeDecorPayload
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.symbolName = symbolName
        self.requirement = requirement
        self.payload = payload
    }

    public var isNoneSlot: Bool {
        payload.isNoneSlot
    }
}

public struct HomeDecorUnlockProgress: Sendable, Equatable {
    public let completedMissionIDs: Set<String>
    public let missionFractions: [String: Double]
    public let hasPlus: Bool
    public let unlockAllOverride: Bool

    public init(
        completedMissionIDs: Set<String> = [],
        missionFractions: [String: Double] = [:],
        hasPlus: Bool = false,
        unlockAllOverride: Bool = false
    ) {
        self.completedMissionIDs = completedMissionIDs
        self.missionFractions = missionFractions
        self.hasPlus = hasPlus
        self.unlockAllOverride = unlockAllOverride
    }

    public func isUnlocked(_ requirement: HomeDecorUnlockRequirement) -> Bool {
        if unlockAllOverride { return true }
        switch requirement {
        case .starter:
            return true
        case let .mission(id):
            return completedMissionIDs.contains(id)
        case let .completedMissionCount(count):
            return completedMissionIDs.count >= count
        case .plus:
            return hasPlus
        }
    }

    public func isUnlocked(_ item: HomeDecorUnlockItem) -> Bool {
        isUnlocked(item.requirement)
    }

    public func progressFraction(for requirement: HomeDecorUnlockRequirement) -> Double {
        if isUnlocked(requirement) { return 1.0 }
        switch requirement {
        case .starter:
            return 1.0
        case let .mission(id):
            return completedMissionIDs.contains(id) ? 1.0 : min(1.0, max(0.0, missionFractions[id] ?? 0.0))
        case let .completedMissionCount(count):
            guard count > 0 else { return 1.0 }
            return min(1.0, max(0.0, Double(completedMissionIDs.count) / Double(count)))
        case .plus:
            return hasPlus ? 1.0 : 0.0
        }
    }

    public func remainingText(for requirement: HomeDecorUnlockRequirement) -> String? {
        guard !isUnlocked(requirement) else { return nil }
        switch requirement {
        case .starter:
            return nil
        case .mission:
            return requirement.hintText
        case let .completedMissionCount(count):
            let remaining = max(1, count - completedMissionIDs.count)
            return coreText("ミッションをあと\(remaining)個達成すると解放されます", "再完成 \(remaining) 個任務即可解鎖")
        case .plus:
            return requirement.hintText
        }
    }

    public var unlockedItemIDs: Set<String> {
        Set(HomeDecorCatalog.allItems.filter { isUnlocked($0) }.map(\.id))
    }

    public var unlockedNonStarterItems: [HomeDecorUnlockItem] {
        HomeDecorCatalog.allItems.filter { $0.requirement != .starter && isUnlocked($0) }
    }

    public var currentMilestoneRank: HomeMilestoneRank? {
        let count = completedMissionIDs.count
        return HomeMilestoneRank.allCases
            .filter { unlockAllOverride || count >= $0.requiredCount }
            .max { $0.requiredCount < $1.requiredCount }
    }

    public var nextMilestoneRank: HomeMilestoneRank? {
        guard !unlockAllOverride else { return nil }
        let count = completedMissionIDs.count
        return HomeMilestoneRank.allCases
            .filter { count < $0.requiredCount }
            .min { $0.requiredCount < $1.requiredCount }
    }
}

public enum HomeDecorCatalog {
    public static let allItems: [HomeDecorUnlockItem] = {
        var items: [HomeDecorUnlockItem] = []

        // Auras
        let auras: [(HomeAuraDecor, String, HomeDecorUnlockRequirement)] = [
            (.none, "nosign", .starter),
            (.stardustRing, "sparkles", .mission("time.hours24")),
            (.moonlitGlow, "moon.stars.fill", .mission("time.overnight1")),
            (.heartOrbit, "heart.circle.fill", .mission("time.streak3")),
            (.rainbowHalo, "rainbow", .mission("time.hours100")),
            (.auroraVeil, "aqi.medium", .completedMissionCount(15)),
            (.goldenCrownRing, "crown.fill", .completedMissionCount(23)),
            (.celestialHalo, "moon.circle.fill", .plus)
        ]
        for (aura, symbol, req) in auras {
            items.append(HomeDecorUnlockItem(
                id: "home.aura.\(aura.rawValue)",
                category: .aura,
                title: aura.displayName,
                symbolName: symbol,
                requirement: req,
                payload: .aura(aura)
            ))
        }

        // Sky Motifs
        let skyMotifs: [(HomeSkyMotifDecor, String, HomeDecorUnlockRequirement)] = [
            (.none, "nosign", .starter),
            (.pastelGarland, "party.popper.fill", .mission("wishes.done1")),
            (.polaroidFloat, "photo.on.rectangle.angled", .mission("memories.photo1")),
            (.paperPlaneTrail, "paperplane.fill", .mission("travel.plan1")),
            (.hotAirBalloon, "balloon.fill", .mission("travel.pref3")),
            (.moonStarMobile, "moon.stars.fill", .mission("time.overnight10")),
            (.worldLanterns, "globe.asia.australia.fill", .mission("travel.world2")),
            (.shootingStarArc, "sparkles", .plus)
        ]
        for (motif, symbol, req) in skyMotifs {
            items.append(HomeDecorUnlockItem(
                id: "home.sky.\(motif.rawValue)",
                category: .skyMotif,
                title: motif.displayName,
                symbolName: symbol,
                requirement: req,
                payload: .skyMotif(motif)
            ))
        }

        // Floating Particles
        let particles: [(HomeParticleDecor, String, HomeDecorUnlockRequirement)] = [
            (.none, "nosign", .starter),
            (.twinkleStars, "star.fill", .mission("time.met1")),
            (.floatingHearts, "heart.fill", .mission("time.met10")),
            (.miniAirplanes, "paperplane.circle.fill", .mission("travel.pin1")),
            (.sakuraPetals, "leaf.fill", .mission("memories.bothPhotos")),
            (.diarySparkles, "wand.and.stars", .mission("memories.memo10")),
            (.prismConfetti, "sparkles", .completedMissionCount(8)),
            (.diamondSparkles, "diamond.fill", .plus)
        ]
        for (particle, symbol, req) in particles {
            items.append(HomeDecorUnlockItem(
                id: "home.particle.\(particle.rawValue)",
                category: .particle,
                title: particle.displayName,
                symbolName: symbol,
                requirement: req,
                payload: .particle(particle)
            ))
        }

        // Title Badges: none + milestone ranks + per-mission titles
        items.append(HomeDecorUnlockItem(
            id: "home.title.none",
            category: .titleBadge,
            title: coreText("なし", "無"),
            symbolName: "nosign",
            requirement: .starter,
            payload: .titleBadge(.none)
        ))
        for rank in HomeMilestoneRank.allCases {
            items.append(HomeDecorUnlockItem(
                id: "home.title.milestone.\(rank.rawValue)",
                category: .titleBadge,
                title: rank.title,
                symbolName: rank.symbolName,
                requirement: .completedMissionCount(rank.requiredCount),
                payload: .titleBadge(.milestone(rank))
            ))
        }
        for mission in PairMissionCatalog.all {
            items.append(HomeDecorUnlockItem(
                id: "home.title.mission.\(mission.id)",
                category: .titleBadge,
                title: mission.title,
                symbolName: mission.symbolName,
                requirement: .mission(mission.id),
                payload: .titleBadge(.mission(mission.id))
            ))
        }

        return items
    }()

    public static let starterItemIDs: Set<String> = Set(
        allItems.filter { $0.requirement == .starter }.map(\.id)
    )

    public static let nonStarterItems: [HomeDecorUnlockItem] = allItems.filter { $0.requirement != .starter }

    private static let itemsByID: [String: HomeDecorUnlockItem] = Dictionary(
        uniqueKeysWithValues: allItems.map { ($0.id, $0) }
    )

    public static func item(for id: String) -> HomeDecorUnlockItem? {
        itemsByID[id]
    }

    public static func items(in category: HomeDecorSlotCategory) -> [HomeDecorUnlockItem] {
        allItems.filter { $0.category == category }
    }
}

public struct MissionRewardDescriptor: Sendable, Equatable, Hashable, Identifiable {
    public enum Kind: Sendable, Equatable, Hashable {
        case bubblePart(BubbleCustomizationCategory)
        case homeDecor(HomeDecorSlotCategory)
        case titleBadge
    }

    public let id: String
    public let title: String
    public let symbolName: String
    public let kind: Kind

    public init(id: String, title: String, symbolName: String, kind: Kind) {
        self.id = id
        self.title = title
        self.symbolName = symbolName
        self.kind = kind
    }
}

public enum MissionRewardCatalog {
    public static func rewards(forMissionID missionID: String) -> [MissionRewardDescriptor] {
        var result: [MissionRewardDescriptor] = []

        for item in BubbleUnlockCatalog.allItems {
            if case let .mission(reqID) = item.requirement, reqID == missionID {
                result.append(MissionRewardDescriptor(
                    id: "reward.\(item.id)",
                    title: item.title,
                    symbolName: item.category.symbolName,
                    kind: .bubblePart(item.category)
                ))
            }
        }

        var badgeReward: MissionRewardDescriptor?
        for item in HomeDecorCatalog.allItems {
            if case let .mission(reqID) = item.requirement, reqID == missionID {
                if item.category == .titleBadge {
                    badgeReward = MissionRewardDescriptor(
                        id: "reward.\(item.id)",
                        title: coreText("称号「\(item.title)」", "稱號「\(item.title)」"),
                        symbolName: "rosette",
                        kind: .titleBadge
                    )
                } else {
                    result.append(MissionRewardDescriptor(
                        id: "reward.\(item.id)",
                        title: item.title,
                        symbolName: item.category.symbolName,
                        kind: .homeDecor(item.category)
                    ))
                }
            }
        }
        if let badgeReward {
            result.append(badgeReward)
        }
        return result
    }

    public static func rewards(forMilestoneCount count: Int) -> [MissionRewardDescriptor] {
        var result: [MissionRewardDescriptor] = []
        for item in HomeDecorCatalog.allItems {
            if case let .completedMissionCount(reqCount) = item.requirement, reqCount == count {
                let kind: MissionRewardDescriptor.Kind = item.category == .titleBadge ? .titleBadge : .homeDecor(item.category)
                let title = item.category == .titleBadge ? coreText("ランク「\(item.title)」", "等級「\(item.title)」") : item.title
                result.append(MissionRewardDescriptor(
                    id: "reward.\(item.id)",
                    title: title,
                    symbolName: item.category == .titleBadge ? "crown.fill" : item.category.symbolName,
                    kind: kind
                ))
            }
        }
        return result
    }
}
