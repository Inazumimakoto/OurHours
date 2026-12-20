import Foundation
import OurHoursWidgetShared

public enum BubbleExpression: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case classic
    case smile
    case sleepy
    case winkLeft
    case squeezed
    case catMouth
    case starry
    case pout
    case heartEyes
    case shy
    case relaxed
    case cool
    case dreamy
    case laughing
    case royalSparkle
    case poppedSurprise
    case mischievous
    case partyPop

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .classic: coreText("おまかせ", "自動")
        case .smile: coreText("にこにこ", "笑咪咪")
        case .sleepy: coreText("すやすや", "睡得好甜")
        case .winkLeft: coreText("ウィンク", "眨眼")
        case .squeezed: coreText("ぎゅっ（><）", "瞇眼（><）")
        case .catMouth: coreText("ねこぐち", "貓咪嘴")
        case .starry: coreText("きらきら", "星星眼")
        case .pout: coreText("ぷくー", "嘟嘴")
        case .heartEyes: coreText("めろめろ", "愛心眼")
        case .shy: coreText("てれてれ", "害羞")
        case .relaxed: coreText("ほっこり", "暖洋洋")
        case .cool: coreText("きりっ", "酷酷的")
        case .dreamy: coreText("うっとり", "陶醉")
        case .laughing: coreText("わはは", "哈哈大笑")
        case .royalSparkle: coreText("きらめき", "閃閃發亮")
        case .poppedSurprise: coreText("びっくり！", "嚇一跳！")
        case .mischievous: coreText("にやり", "偷笑")
        case .partyPop: coreText("わくわく！", "好期待！")
        }
    }
}

public enum BubbleEars: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case catEars
    case dogEars
    case koalaEars
    case bunnyEars
    case bearEars

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .catEars: coreText("ねこ耳", "貓耳")
        case .dogEars: coreText("いぬ耳", "狗耳")
        case .koalaEars: coreText("コアラ耳", "無尾熊耳朵")
        case .bunnyEars: coreText("うさぎ耳", "兔耳")
        case .bearEars: coreText("くま耳", "熊耳")
        }
    }
}

public enum BubbleHeadwear: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case ribbon
    case crown
    case tiara
    case santaHat
    case snowmanHat
    case flowerCrown
    case strawHat
    case beret
    case heartHeadband
    case partyHat
    case witchHat
    case newYearMikan
    case oniHorns
    case risingSunHeadband
    case peachBlossom
    case jesterHat
    case easterEggHat
    case samuraiKabuto
    case frogRainHat
    case tanabataStar
    case festivalMask
    case moonDango
    case countdownSpark
    case nightCap
    case explorerHat
    case wishStarHairpin
    case angelHalo
    case royalCrownGem

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .ribbon: coreText("リボン", "蝴蝶結")
        case .crown: coreText("おうかん", "皇冠")
        case .tiara: coreText("ティアラ", "小王冠")
        case .santaHat: coreText("サンタ帽", "聖誕帽")
        case .snowmanHat: coreText("雪だるまバケツ", "雪人水桶帽")
        case .flowerCrown: coreText("花かんむり", "花冠")
        case .strawHat: coreText("麦わら帽子", "草帽")
        case .beret: coreText("ベレー帽", "貝雷帽")
        case .heartHeadband: coreText("ハートカチューシャ", "愛心髮箍")
        case .partyHat: coreText("お誕生日ハット", "生日派對帽")
        case .witchHat: coreText("まじょ帽子", "女巫帽")
        case .newYearMikan: coreText("かがみもちみかん", "鏡餅上的橘子")
        case .oniHorns: coreText("おにのツノ", "小鬼角")
        case .risingSunHeadband: coreText("お祝いハチマキ", "慶典頭巾")
        case .peachBlossom: coreText("ももの花かんざし", "桃花髮簪")
        case .jesterHat: coreText("ピエロ帽", "小丑帽")
        case .easterEggHat: coreText("イースターエッグ", "復活節彩蛋")
        case .samuraiKabuto: coreText("おりがみカブト", "摺紙武士頭盔")
        case .frogRainHat: coreText("かえるレイン帽", "青蛙雨帽")
        case .tanabataStar: coreText("おりひめ星飾り", "織女星髮飾")
        case .festivalMask: coreText("お祭りきつね面", "祭典狐狸面具")
        case .moonDango: coreText("お月見だんご", "賞月糰子")
        case .countdownSpark: coreText("年越しクラッカー", "跨年禮炮")
        case .nightCap: coreText("ナイトキャップ", "睡帽")
        case .explorerHat: coreText("探検ハット", "探險帽")
        case .wishStarHairpin: coreText("お星さまヘアピン", "星星髮夾")
        case .angelHalo: coreText("エンジェルリング", "天使光環")
        case .royalCrownGem: coreText("ロイヤルジュエル", "皇家寶石")
        }
    }
}

public enum BubbleOutfit: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case bowTie
    case sailorCollar
    case scarf
    case hoodie
    case overalls
    case ribbonDress
    case santaSuit
    case snowmanBody
    case kimonoCollar
    case halloweenCape
    case chocolateApron
    case whiteDayTuxedo
    case raincoat
    case yukataCollar
    case pajamaCollar
    case cameraStrap
    case angelWings
    case velvetCape

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .bowTie: coreText("ちょうネクタイ", "領結")
        case .sailorCollar: coreText("セーラー服", "水手服")
        case .scarf: coreText("マフラー", "圍巾")
        case .hoodie: coreText("パーカー", "連帽上衣")
        case .overalls: coreText("オーバーオール", "吊帶褲")
        case .ribbonDress: coreText("フリルワンピ", "荷葉邊洋裝")
        case .santaSuit: coreText("サンタ服", "聖誕裝")
        case .snowmanBody: coreText("雪だるまコーデ", "雪人裝")
        case .kimonoCollar: coreText("はれぎ", "和服禮裝")
        case .halloweenCape: coreText("おばけマント", "小幽靈披風")
        case .chocolateApron: coreText("ショコラリボン", "巧克力緞帶")
        case .whiteDayTuxedo: coreText("タキシード", "燕尾服")
        case .raincoat: coreText("レインコート", "雨衣")
        case .yukataCollar: coreText("ゆかた", "浴衣")
        case .pajamaCollar: coreText("パジャマえり", "睡衣領")
        case .cameraStrap: coreText("ミニカメラ", "迷你相機")
        case .angelWings: coreText("えんじぇるの羽", "天使翅膀")
        case .velvetCape: coreText("ベルベットマント", "天鵝絨披風")
        }
    }
}

public enum BubbleEyebrows: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case soft
    case thick
    case arched
    case worried

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .soft: coreText("ふんわり眉", "柔和眉")
        case .thick: coreText("太まゆ", "濃眉")
        case .arched: coreText("きりり眉", "英氣眉")
        case .worried: coreText("たれ眉", "八字眉")
        }
    }
}

public enum BubbleFacialHair: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case catWhiskers
    case gentlemanMustache
    case fullBeard
    case santaBeard

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .catWhiskers: coreText("ねこひげ", "貓鬍鬚")
        case .gentlemanMustache: coreText("ちょびひげ", "小鬍子")
        case .fullBeard: coreText("ふわひげ", "蓬鬆大鬍子")
        case .santaBeard: coreText("サンタひげ", "聖誕老公公的鬍子")
        }
    }
}

public enum BubbleEyewear: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case roundGlasses
    case squareGlasses
    case heartGlasses
    case sunglasses
    case starGlasses
    case grouchoGlasses
    case pilotGoggles
    case crystalMonocle

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .roundGlasses: coreText("丸めがね", "圓框眼鏡")
        case .squareGlasses: coreText("スクエアめがね", "方框眼鏡")
        case .heartGlasses: coreText("ハートめがね", "愛心眼鏡")
        case .sunglasses: coreText("サングラス", "太陽眼鏡")
        case .starGlasses: coreText("スターめがね", "星星眼鏡")
        case .grouchoGlasses: coreText("ひげめがね", "鬍子眼鏡")
        case .pilotGoggles: coreText("パイロットゴーグル", "飛行護目鏡")
        case .crystalMonocle: coreText("クリスタルモノクル", "水晶單片眼鏡")
        }
    }
}

public enum BubbleMole: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case underLeftEye
    case underRightEye
    case nearMouth
    case cheek

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .underLeftEye: coreText("泣きぼくろ（左）", "淚痣（左）")
        case .underRightEye: coreText("泣きぼくろ（右）", "淚痣（右）")
        case .nearMouth: coreText("口もとぼくろ", "嘴角痣")
        case .cheek: coreText("ほっぺぼくろ", "臉頰痣")
        }
    }
}

public enum BubbleMakeup: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case none
    case rosyCheeks
    case freckles
    case glitterTears
    case starStamps
    case goldHighlighter
    case milkyWayGlow
    case heartStamps
    case sakuraPetals
    case snowCrystals
    case pastelConfetti
    case spookyMoon
    case diamondDust

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: coreText("なし", "無")
        case .rosyCheeks: coreText("じゅわっとチーク", "粉嫩腮紅")
        case .freckles: coreText("そばかす", "雀斑")
        case .glitterTears: coreText("うるうるラメ", "水光亮片")
        case .starStamps: coreText("お星さまシール", "星星貼紙")
        case .goldHighlighter: coreText("きらめきハイライト", "亮澤妝")
        case .milkyWayGlow: coreText("あまのがわメイク", "銀河妝")
        case .heartStamps: coreText("ハートシール", "愛心貼紙")
        case .sakuraPetals: coreText("さくらチーク", "櫻花腮紅")
        case .snowCrystals: coreText("ゆき結晶ペイント", "雪花彩繪")
        case .pastelConfetti: coreText("イースターペイント", "復活節彩繪")
        case .spookyMoon: coreText("こあくまメイク", "小惡魔妝")
        case .diamondDust: coreText("ダイヤダスト", "鑽石星塵")
        }
    }
}

public struct BubbleDecorationLoadout: Codable, Sendable, Equatable, Hashable {
    public var ears: BubbleEars
    public var headwear: BubbleHeadwear
    public var outfit: BubbleOutfit
    public var eyebrows: BubbleEyebrows
    public var facialHair: BubbleFacialHair
    public var eyewear: BubbleEyewear
    public var moles: Set<BubbleMole>
    public var makeup: BubbleMakeup

    public static let none = BubbleDecorationLoadout()

    private enum CodingKeys: String, CodingKey {
        case ears
        case headwear
        case outfit
        case eyebrows
        case facialHair
        case eyewear
        case moles
        case makeup
    }

    private enum LegacyCodingKeys: String, CodingKey {
        case headAccessory
        case mole
    }

    public init(
        ears: BubbleEars = .none,
        headwear: BubbleHeadwear = .none,
        outfit: BubbleOutfit = .none,
        eyebrows: BubbleEyebrows = .none,
        facialHair: BubbleFacialHair = .none,
        eyewear: BubbleEyewear = .none,
        moles: Set<BubbleMole> = [],
        makeup: BubbleMakeup = .none
    ) {
        self.ears = ears
        self.headwear = headwear
        self.outfit = outfit
        self.eyebrows = eyebrows
        self.facialHair = facialHair
        self.eyewear = eyewear
        self.moles = moles.filter { $0 != .none }
        self.makeup = makeup
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let legacy = try decoder.container(keyedBy: LegacyCodingKeys.self)

        let legacyHeadRaw = try legacy.decodeIfPresent(String.self, forKey: .headAccessory)
        if let rawEars = try container.decodeIfPresent(String.self, forKey: .ears) {
            ears = BubbleEars(rawValue: rawEars) ?? .none
        } else if let legacyHeadRaw {
            ears = BubbleEars(rawValue: legacyHeadRaw) ?? .none
        } else {
            ears = .none
        }

        if let rawHeadwear = try container.decodeIfPresent(String.self, forKey: .headwear) {
            headwear = BubbleHeadwear(rawValue: rawHeadwear) ?? .none
        } else if let legacyHeadRaw {
            headwear = BubbleHeadwear(rawValue: legacyHeadRaw) ?? .none
        } else {
            headwear = .none
        }

        outfit = try container.decodeIfPresent(String.self, forKey: .outfit)
            .flatMap(BubbleOutfit.init(rawValue:)) ?? .none
        eyebrows = try container.decodeIfPresent(String.self, forKey: .eyebrows)
            .flatMap(BubbleEyebrows.init(rawValue:)) ?? .none
        facialHair = try container.decodeIfPresent(String.self, forKey: .facialHair)
            .flatMap(BubbleFacialHair.init(rawValue:)) ?? .none
        eyewear = try container.decodeIfPresent(String.self, forKey: .eyewear)
            .flatMap(BubbleEyewear.init(rawValue:)) ?? .none

        if let rawMoles = try container.decodeIfPresent([String].self, forKey: .moles) {
            moles = Set(rawMoles.compactMap(BubbleMole.init(rawValue:)).filter { $0 != .none })
        } else if let legacyMoleRaw = try legacy.decodeIfPresent(String.self, forKey: .mole),
                  let legacyMole = BubbleMole(rawValue: legacyMoleRaw),
                  legacyMole != .none {
            moles = [legacyMole]
        } else {
            moles = []
        }

        makeup = try container.decodeIfPresent(String.self, forKey: .makeup)
            .flatMap(BubbleMakeup.init(rawValue:)) ?? .none
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(ears.rawValue, forKey: .ears)
        try container.encode(headwear.rawValue, forKey: .headwear)
        try container.encode(outfit.rawValue, forKey: .outfit)
        try container.encode(eyebrows.rawValue, forKey: .eyebrows)
        try container.encode(facialHair.rawValue, forKey: .facialHair)
        try container.encode(eyewear.rawValue, forKey: .eyewear)
        try container.encode(moles.map(\.rawValue).sorted(), forKey: .moles)
        try container.encode(makeup.rawValue, forKey: .makeup)
    }

    public mutating func toggleMole(_ mole: BubbleMole) {
        if mole == .none {
            moles.removeAll()
        } else if moles.contains(mole) {
            moles.remove(mole)
        } else {
            moles.insert(mole)
        }
    }

    public var isEmpty: Bool {
        ears == .none
            && headwear == .none
            && outfit == .none
            && eyebrows == .none
            && facialHair == .none
            && eyewear == .none
            && moles.isEmpty
            && makeup == .none
    }

    public var sortKey: String {
        let moleList = moles.map(\.rawValue).sorted().joined(separator: ",")
        return [
            ears.rawValue,
            headwear.rawValue,
            outfit.rawValue,
            eyebrows.rawValue,
            facialHair.rawValue,
            eyewear.rawValue,
            moleList,
            makeup.rawValue
        ].joined(separator: "|")
    }
}

public enum BubbleCustomizationCategory: String, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case color
    case expression
    case makeup
    case ears
    case headwear
    case outfit
    case eyebrows
    case facialHair
    case eyewear
    case mole

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .color: coreText("色", "顏色")
        case .expression: "表情"
        case .makeup: coreText("メイク", "彩妝")
        case .ears: coreText("耳", "耳朵")
        case .headwear: coreText("あたま", "頭飾")
        case .outfit: coreText("ふく", "服裝")
        case .eyebrows: coreText("まゆげ", "眉毛")
        case .facialHair: coreText("ひげ", "鬍鬚")
        case .eyewear: coreText("めがね", "眼鏡")
        case .mole: coreText("ほくろ", "痣")
        }
    }

    public var symbolName: String {
        switch self {
        case .color: "paintpalette.fill"
        case .expression: "face.smiling.inverse"
        case .makeup: "sparkles"
        case .ears: "pawprint.fill"
        case .headwear: "crown.fill"
        case .outfit: "tshirt.fill"
        case .eyebrows: "eyebrow"
        case .facialHair: "mustache.fill"
        case .eyewear: "eyeglasses"
        case .mole: "sparkle"
        }
    }
}

public enum BubbleEventKind: String, Codable, Sendable, Equatable, Hashable, CaseIterable, Identifiable {
    case spring
    case summer
    case autumn
    case winter
    case newYear
    case setsubun
    case foundationDay
    case valentinesDay
    case hinamatsuri
    case whiteDay
    case aprilFools
    case easter
    case childrensDay
    case rainySeason
    case tanabata
    case summerFestival
    case otsukimi
    case halloween
    case christmas
    case newYearsEve
    case myBirthday
    case partnerBirthday
    case anniversary

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .spring: "春"
        case .summer: "夏"
        case .autumn: "秋"
        case .winter: "冬"
        case .newYear: coreText("お正月", "新年")
        case .setsubun: "節分"
        case .foundationDay: coreText("建国記念の日", "日本建國紀念日")
        case .valentinesDay: coreText("バレンタイン", "情人節")
        case .hinamatsuri: coreText("ひなまつり", "女兒節")
        case .whiteDay: coreText("ホワイトデー", "白色情人節")
        case .aprilFools: coreText("エイプリルフール", "愚人節")
        case .easter: coreText("イースター", "復活節")
        case .childrensDay: coreText("こどもの日", "兒童節")
        case .rainySeason: coreText("梅雨", "梅雨季")
        case .tanabata: "七夕"
        case .summerFestival: coreText("夏祭り", "夏日祭典")
        case .otsukimi: coreText("お月見", "賞月")
        case .halloween: coreText("ハロウィン", "萬聖節")
        case .christmas: coreText("クリスマス", "聖誕節")
        case .newYearsEve: coreText("大晦日", "跨年夜")
        case .myBirthday: coreText("自分の誕生日", "我的生日")
        case .partnerBirthday: coreText("相手の誕生日", "對方的生日")
        case .anniversary: coreText("記念日", "紀念日")
        }
    }

    public var unlockConditionLabel: String {
        switch self {
        case .spring: coreText("春（3〜5月）", "春季（3～5 月）")
        case .summer: coreText("夏（6〜8月）", "夏季（6～8 月）")
        case .autumn: coreText("秋（9〜11月）", "秋季（9～11 月）")
        case .winter: coreText("冬（12〜2月）", "冬季（12～2 月）")
        case .newYear: coreText("お正月（1/1〜7）", "新年（1/1～1/7）")
        case .setsubun: coreText("節分（2/1〜3）", "節分（2/1～2/3）")
        case .foundationDay: coreText("建国記念の日（2/11）", "日本建國紀念日（2/11）")
        case .valentinesDay: coreText("バレンタイン（2/1〜14）", "情人節（2/1～2/14）")
        case .hinamatsuri: coreText("ひなまつり（3/1〜3）", "女兒節（3/1～3/3）")
        case .whiteDay: coreText("ホワイトデー（3/1〜14）", "白色情人節（3/1～3/14）")
        case .aprilFools: coreText("エイプリルフール（4/1）", "愚人節（4/1）")
        case .easter: coreText("イースター（春）", "復活節（春季）")
        case .childrensDay: coreText("こどもの日（5/1〜5）", "兒童節（5/1～5/5）")
        case .rainySeason: coreText("梅雨（6/10〜7/5）", "梅雨季（6/10～7/5）")
        case .tanabata: coreText("七夕（7/1〜7）", "七夕（7/1～7/7）")
        case .summerFestival: coreText("夏祭り（8/1〜20）", "夏日祭典（8/1～8/20）")
        case .otsukimi: coreText("お月見（9/10〜30）", "賞月（9/10～9/30）")
        case .halloween: coreText("ハロウィン（10/15〜31）", "萬聖節（10/15～10/31）")
        case .christmas: coreText("クリスマス（12/1〜25）", "聖誕節（12/1～12/25）")
        case .newYearsEve: coreText("大晦日（12/31）", "跨年夜（12/31）")
        case .myBirthday: coreText("自分の誕生日", "我的生日")
        case .partnerBirthday: coreText("相手の誕生日", "對方的生日")
        case .anniversary: coreText("記念日", "紀念日")
        }
    }

    public var hintText: String {
        switch self {
        case .spring, .summer, .autumn, .winter:
            coreText("\(unlockConditionLabel)の季節にアプリを開くか記録すると解放されます", "在\(unlockConditionLabel)開啟 App 或留下紀錄即可解鎖")
        case .foundationDay, .aprilFools, .newYearsEve:
            coreText("\(unlockConditionLabel)にアプリを開くか記録すると解放されます", "在\(unlockConditionLabel)開啟 App 或留下紀錄即可解鎖")
        case .easter:
            coreText("イースターの時期（復活祭の前後）にアプリを開くか記録すると解放されます", "在復活節前後開啟 App 或留下紀錄即可解鎖")
        case .newYear, .setsubun, .valentinesDay, .hinamatsuri, .whiteDay, .childrensDay,
                .rainySeason, .tanabata, .summerFestival, .otsukimi, .halloween, .christmas:
            coreText("\(unlockConditionLabel)の期間中にアプリを開くか記録すると解放されます", "在\(unlockConditionLabel)期間開啟 App 或留下紀錄即可解鎖")
        case .myBirthday:
            coreText("設定した自分の誕生日を迎えると解放されます", "到了你設定的生日就會解鎖")
        case .partnerBirthday:
            coreText("相手の誕生日を迎えると解放されます", "到了對方的生日就會解鎖")
        case .anniversary:
            coreText("設定した記念日を迎えると解放されます", "到了你設定的紀念日就會解鎖")
        }
    }
}

public enum BubbleEventDetector {
    /// Anonymous Gregorian Easter Sunday algorithm (Meeus/Jones/Butcher).
    public static func gregorianEasterDate(year: Int) -> CalendarDateValue {
        let a = year % 19
        let b = year / 100
        let c = year % 100
        let d = b / 4
        let e = b % 4
        let f = (b + 8) / 25
        let g = (b - f + 1) / 3
        let h = (19 * a + b - d - g + 15) % 30
        let i = c / 4
        let k = c % 4
        let l = (32 + 2 * e + 2 * i - h - k) % 7
        let m = (a + 11 * h + 22 * l) / 451
        let month = (h + l - 7 * m + 114) / 31
        let day = ((h + l - 7 * m + 114) % 31) + 1
        return CalendarDateValue(year: year, month: month, day: day)
    }

    public static func detectedEvents(
        asOf referenceDate: Date,
        encounterDates: [Date] = [],
        anniversary: CalendarDateValue?,
        myBirthday: CalendarDateValue?,
        partnerBirthday: CalendarDateValue?,
        calendar: Calendar = CalendarDateValue.gregorianCurrent
    ) -> Set<BubbleEventKind> {
        var civilCalendar = Calendar(identifier: .gregorian)
        civilCalendar.timeZone = calendar.timeZone

        var result = Set<BubbleEventKind>()
        let probeDates = [referenceDate] + encounterDates

        for date in probeDates {
            let comps = civilCalendar.dateComponents([.year, .month, .day], from: date)
            if let year = comps.year, let month = comps.month, let day = comps.day {
                switch month {
                case 3, 4, 5: result.insert(.spring)
                case 6, 7, 8: result.insert(.summer)
                case 9, 10, 11: result.insert(.autumn)
                case 12, 1, 2: result.insert(.winter)
                default: break
                }

                if month == 1 && (1...7).contains(day) { result.insert(.newYear) }
                if month == 2 && (1...3).contains(day) { result.insert(.setsubun) }
                if month == 2 && day == 11 { result.insert(.foundationDay) }
                if month == 2 && (1...14).contains(day) { result.insert(.valentinesDay) }
                if month == 3 && (1...3).contains(day) { result.insert(.hinamatsuri) }
                if month == 3 && (1...14).contains(day) { result.insert(.whiteDay) }
                if month == 4 && day == 1 { result.insert(.aprilFools) }
                if month == 5 && (1...5).contains(day) { result.insert(.childrensDay) }
                if (month == 6 && day >= 10) || (month == 7 && day <= 5) { result.insert(.rainySeason) }
                if month == 7 && (1...7).contains(day) { result.insert(.tanabata) }
                if month == 8 && (1...20).contains(day) { result.insert(.summerFestival) }
                if month == 9 && (10...30).contains(day) { result.insert(.otsukimi) }
                if month == 10 && (15...31).contains(day) { result.insert(.halloween) }
                if month == 12 && (1...25).contains(day) { result.insert(.christmas) }
                if month == 12 && day == 31 { result.insert(.newYearsEve) }

                let easterDate = gregorianEasterDate(year: year).toDate(calendar: civilCalendar)
                let easterStart = civilCalendar.startOfDay(for: easterDate)
                let probeStart = civilCalendar.startOfDay(for: date)
                if let diffDays = civilCalendar.dateComponents([.day], from: easterStart, to: probeStart).day,
                   (-7...2).contains(diffDays) {
                    result.insert(.easter)
                }
            }

            let specialEvents = SpecialDayCalculator.events(
                on: date,
                anniversary: anniversary,
                myBirthday: myBirthday,
                partnerBirthday: partnerBirthday,
                calendar: civilCalendar
            )
            for special in specialEvents {
                switch special {
                case .anniversary: result.insert(.anniversary)
                case .myBirthday: result.insert(.myBirthday)
                case .partnerBirthday: result.insert(.partnerBirthday)
                case .seasonal(.valentinesDay): result.insert(.valentinesDay)
                case .seasonal(.whiteDay): result.insert(.whiteDay)
                case .seasonal(.christmas): result.insert(.christmas)
                }
            }
        }

        if let anniversary,
           let days = SpecialDayCalculator.daysTogether(since: anniversary, asOf: referenceDate, calendar: civilCalendar),
           days >= 365 {
            result.insert(.anniversary)
        }

        return result
    }
}

public enum BubbleUnlockRequirement: Sendable, Equatable, Hashable {
    case starter
    case cumulativeHours(Int)
    case daysTogether(Int)
    case event(BubbleEventKind)
    case mission(String)
    case completedMissionCount(Int)
    case secretRapidPop
    case plus

    public var requirementLabel: String {
        switch self {
        case .starter: coreText("最初から", "預設")
        case let .cumulativeHours(hours): coreText("累計 \(hours)時間", "累計 \(hours) 小時")
        case let .daysTogether(days): coreText("\(days)日目", "第 \(days) 天")
        case let .event(eventKind): eventKind.unlockConditionLabel
        case let .mission(id):
            PairMissionCatalog.definition(for: id).map { coreText("ミッション「\($0.title)」", "任務「\($0.title)」") } ?? coreText("ミッション達成", "完成任務")
        case let .completedMissionCount(count):
            coreText("ミッション \(count)個達成", "完成 \(count) 個任務")
        case .secretRapidPop: coreText("ひみつの条件", "隱藏條件")
        case .plus: "Plus 限定"
        }
    }

    public var isSecret: Bool {
        if case .secretRapidPop = self { return true }
        return false
    }

    public var isEvent: Bool {
        if case .event = self { return true }
        return false
    }

    public var isMission: Bool {
        switch self {
        case .mission, .completedMissionCount: return true
        default: return false
        }
    }

    public var isPlus: Bool {
        if case .plus = self { return true }
        return false
    }
}

public enum BubbleUnlockPayload: Sendable, Equatable, Hashable {
    case color(BubbleColorTheme)
    case expression(BubbleExpression)
    case makeup(BubbleMakeup)
    case ears(BubbleEars)
    case headwear(BubbleHeadwear)
    case outfit(BubbleOutfit)
    case eyebrows(BubbleEyebrows)
    case facialHair(BubbleFacialHair)
    case eyewear(BubbleEyewear)
    case mole(BubbleMole)

    public var isNoneSlot: Bool {
        switch self {
        case .color, .expression: false
        case let .makeup(v): v == .none
        case let .ears(v): v == .none
        case let .headwear(v): v == .none
        case let .outfit(v): v == .none
        case let .eyebrows(v): v == .none
        case let .facialHair(v): v == .none
        case let .eyewear(v): v == .none
        case let .mole(v): v == .none
        }
    }
}

public struct BubbleUnlockItem: Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let category: BubbleCustomizationCategory
    public let title: String
    public let requirement: BubbleUnlockRequirement
    public let payload: BubbleUnlockPayload

    public init(
        id: String,
        category: BubbleCustomizationCategory,
        title: String,
        requirement: BubbleUnlockRequirement,
        payload: BubbleUnlockPayload
    ) {
        self.id = id
        self.category = category
        self.title = title
        self.requirement = requirement
        self.payload = payload
    }

    public var isNoneSlot: Bool {
        payload.isNoneSlot
    }
}

public struct BubbleUnlockProgress: Sendable, Equatable {
    public static let maxTargetHours = 1095
    public static let maxTargetDays = 365

    public let cumulativeSeconds: TimeInterval
    public let effectiveDays: Int
    public let hasDiscoveredSecretPop: Bool
    public let achievedEvents: Set<BubbleEventKind>
    public let completedMissionIDs: Set<String>
    public let missionFractions: [String: Double]
    public let hasPlus: Bool
    public let unlockAllOverride: Bool

    public init(
        cumulativeSeconds: TimeInterval,
        effectiveDays: Int,
        hasDiscoveredSecretPop: Bool,
        achievedEvents: Set<BubbleEventKind> = [],
        completedMissionIDs: Set<String> = [],
        missionFractions: [String: Double] = [:],
        hasPlus: Bool = false,
        unlockAllOverride: Bool = false
    ) {
        self.cumulativeSeconds = max(0, cumulativeSeconds)
        self.effectiveDays = max(0, effectiveDays)
        self.hasDiscoveredSecretPop = hasDiscoveredSecretPop
        self.achievedEvents = achievedEvents
        self.completedMissionIDs = completedMissionIDs
        self.missionFractions = missionFractions
        self.hasPlus = hasPlus
        self.unlockAllOverride = unlockAllOverride
    }

    public var cumulativeHours: Double {
        cumulativeSeconds / 3600.0
    }

    public func isUnlocked(_ requirement: BubbleUnlockRequirement) -> Bool {
        if unlockAllOverride { return true }
        switch requirement {
        case .starter:
            return true
        case let .cumulativeHours(targetHours):
            return cumulativeSeconds >= TimeInterval(targetHours) * 3600.0
        case let .daysTogether(targetDays):
            return effectiveDays >= targetDays
        case let .event(eventKind):
            return achievedEvents.contains(eventKind)
        case let .mission(missionID):
            return completedMissionIDs.contains(missionID)
        case let .completedMissionCount(count):
            return completedMissionIDs.count >= count
        case .secretRapidPop:
            return hasDiscoveredSecretPop
        case .plus:
            return hasPlus
        }
    }

    public func isUnlocked(_ item: BubbleUnlockItem) -> Bool {
        isUnlocked(item.requirement)
    }

    public func progressFraction(for requirement: BubbleUnlockRequirement) -> Double {
        if isUnlocked(requirement) { return 1.0 }
        switch requirement {
        case .starter:
            return 1.0
        case let .cumulativeHours(targetHours):
            guard targetHours > 0 else { return 1.0 }
            return min(1.0, max(0.0, cumulativeHours / Double(targetHours)))
        case let .daysTogether(targetDays):
            guard targetDays > 0 else { return 1.0 }
            return min(1.0, max(0.0, Double(effectiveDays) / Double(targetDays)))
        case let .event(eventKind):
            return achievedEvents.contains(eventKind) ? 1.0 : 0.0
        case let .mission(missionID):
            return completedMissionIDs.contains(missionID)
                ? 1.0
                : min(1.0, max(0.0, missionFractions[missionID] ?? 0.0))
        case let .completedMissionCount(count):
            guard count > 0 else { return 1.0 }
            return min(1.0, max(0.0, Double(completedMissionIDs.count) / Double(count)))
        case .secretRapidPop:
            return hasDiscoveredSecretPop ? 1.0 : 0.0
        case .plus:
            return hasPlus ? 1.0 : 0.0
        }
    }

    public func remainingText(for requirement: BubbleUnlockRequirement) -> String? {
        guard !isUnlocked(requirement) else { return nil }
        switch requirement {
        case .starter:
            return nil
        case let .cumulativeHours(targetHours):
            let remainingSeconds = max(0, TimeInterval(targetHours) * 3600.0 - cumulativeSeconds)
            let remHours = Int(remainingSeconds) / 3600
            let remMinutes = max(1, (Int(remainingSeconds) % 3600 + 59) / 60)
            if remHours > 0 {
                return coreText("あと約\(remHours)時間", "還差約 \(remHours) 小時")
            }
            return coreText("あと\(remMinutes)分", "還差 \(remMinutes) 分鐘")
        case let .daysTogether(targetDays):
            let remainingDays = max(1, targetDays - effectiveDays)
            return coreText("あと\(remainingDays)日", "還差 \(remainingDays) 天")
        case let .event(eventKind):
            return eventKind.hintText
        case let .mission(missionID):
            if let def = PairMissionCatalog.definition(for: missionID) {
                return coreText("ミッション「\(def.title)」(\(def.subtitle))を達成すると解放されます", "完成「\(def.title)」任務（\(def.subtitle)）即可解鎖")
            }
            return coreText("対象ミッションを達成すると解放されます", "完成指定任務即可解鎖")
        case let .completedMissionCount(count):
            let remaining = max(1, count - completedMissionIDs.count)
            return coreText("ミッションをあと\(remaining)個達成すると解放されます", "再完成 \(remaining) 個任務即可解鎖")
        case .secretRapidPop:
            return coreText("ホームのシャボン玉を素早く連打すると…？", "試試看快速連點首頁的泡泡…？")
        case .plus:
            return coreText("OurHours Plus 限定アイテムです", "這是 OurHours Plus 專屬物品")
        }
    }

    public var unlockedItemIDs: Set<String> {
        Set(BubbleUnlockCatalog.allItems.filter { isUnlocked($0) }.map(\.id))
    }

    public var unlockedNonStarterItems: [BubbleUnlockItem] {
        BubbleUnlockCatalog.allItems.filter { $0.requirement != .starter && isUnlocked($0) }
    }
}

public enum BubbleUnlockCatalog {
    public static let allItems: [BubbleUnlockItem] = {
        var items: [BubbleUnlockItem] = []

        // Colors (7 starters + 9 time/day + 3 event = 19)
        let colorRequirements: [(BubbleColorTheme, BubbleUnlockRequirement)] = [
            (.clear, .starter),
            (.skyBlue, .starter),
            (.sakuraPink, .starter),
            (.lavender, .starter),
            (.mint, .starter),
            (.honeyYellow, .starter),
            (.coral, .starter),
            (.peachCream, .cumulativeHours(6)),
            (.matcha, .cumulativeHours(100)),
            (.sunsetGlow, .daysTogether(100)),
            (.sodaPop, .cumulativeHours(200)),
            (.moonlight, .daysTogether(180)),
            (.berryRose, .cumulativeHours(450)),
            (.oceanDeep, .cumulativeHours(680)),
            (.champagneGold, .cumulativeHours(950)),
            (.auroraPrism, .cumulativeHours(1095)),
            (.snowCrystal, .event(.winter)),
            (.santaRuby, .event(.christmas)),
            (.chocoMocha, .event(.valentinesDay)),
            (.crimsonDawn, .event(.foundationDay)),
            (.easterPastel, .event(.easter)),
            (.milkyWay, .event(.tanabata)),
            (.passportBlue, .mission("travel.world2")),
            (.dreamyAurora, .mission("wishes.done10")),
            (.roseQuartz, .plus),
            (.midnightGalaxy, .plus),
            (.pearlIridescent, .plus)
        ]
        for (color, req) in colorRequirements {
            items.append(BubbleUnlockItem(
                id: "color.\(color.rawValue)",
                category: .color,
                title: color.displayName,
                requirement: req,
                payload: .color(color)
            ))
        }

        // Expressions (3 starters + 12 progression + 2 event + 1 secret = 18)
        let expressionRequirements: [(BubbleExpression, BubbleUnlockRequirement)] = [
            (.classic, .starter),
            (.smile, .starter),
            (.sleepy, .starter),
            (.winkLeft, .cumulativeHours(3)),
            (.squeezed, .daysTogether(3)),
            (.starry, .daysTogether(7)),
            (.catMouth, .cumulativeHours(10)),
            (.heartEyes, .daysTogether(30)),
            (.pout, .cumulativeHours(36)),
            (.relaxed, .daysTogether(60)),
            (.shy, .cumulativeHours(150)),
            (.dreamy, .daysTogether(150)),
            (.cool, .cumulativeHours(350)),
            (.laughing, .cumulativeHours(550)),
            (.royalSparkle, .daysTogether(365)),
            (.mischievous, .event(.aprilFools)),
            (.partyPop, .event(.newYearsEve)),
            (.poppedSurprise, .secretRapidPop)
        ]
        for (expr, req) in expressionRequirements {
            items.append(BubbleUnlockItem(
                id: "expression.\(expr.rawValue)",
                category: .expression,
                title: expr.displayName,
                requirement: req,
                payload: .expression(expr)
            ))
        }

        // Ears (none + 5 unlockables = 6)
        let earRequirements: [(BubbleEars, BubbleUnlockRequirement)] = [
            (.none, .starter),
            (.catEars, .cumulativeHours(15)),
            (.bunnyEars, .daysTogether(180)),
            (.dogEars, .cumulativeHours(200)),
            (.bearEars, .daysTogether(300)),
            (.koalaEars, .cumulativeHours(550))
        ]
        for (ear, req) in earRequirements {
            items.append(BubbleUnlockItem(
                id: "ears.\(ear.rawValue)",
                category: .ears,
                title: ear.displayName,
                requirement: req,
                payload: .ears(ear)
            ))
        }

        // Headwear (none + 2 time/day + 21 event = 24)
        let headwearRequirements: [(BubbleHeadwear, BubbleUnlockRequirement)] = [
            (.none, .starter),
            (.ribbon, .daysTogether(14)),
            (.crown, .cumulativeHours(1095)),
            (.tiara, .event(.anniversary)),
            (.santaHat, .event(.christmas)),
            (.snowmanHat, .event(.winter)),
            (.flowerCrown, .event(.spring)),
            (.strawHat, .event(.summer)),
            (.beret, .event(.autumn)),
            (.heartHeadband, .event(.valentinesDay)),
            (.partyHat, .event(.myBirthday)),
            (.witchHat, .event(.halloween)),
            (.newYearMikan, .event(.newYear)),
            (.oniHorns, .event(.setsubun)),
            (.risingSunHeadband, .event(.foundationDay)),
            (.peachBlossom, .event(.hinamatsuri)),
            (.jesterHat, .event(.aprilFools)),
            (.easterEggHat, .event(.easter)),
            (.samuraiKabuto, .event(.childrensDay)),
            (.frogRainHat, .event(.rainySeason)),
            (.tanabataStar, .event(.tanabata)),
            (.festivalMask, .event(.summerFestival)),
            (.moonDango, .event(.otsukimi)),
            (.countdownSpark, .event(.newYearsEve)),
            (.nightCap, .mission("time.overnight1")),
            (.explorerHat, .mission("travel.pref3")),
            (.wishStarHairpin, .mission("wishes.done1")),
            (.angelHalo, .plus),
            (.royalCrownGem, .plus)
        ]
        for (hw, req) in headwearRequirements {
            items.append(BubbleUnlockItem(
                id: "headwear.\(hw.rawValue)",
                category: .headwear,
                title: hw.displayName,
                requirement: req,
                payload: .headwear(hw)
            ))
        }

        // Outfits (none + 6 time/day + 8 event + 2 mission = 17)
        let outfitRequirements: [(BubbleOutfit, BubbleUnlockRequirement)] = [
            (.none, .starter),
            (.bowTie, .cumulativeHours(24)),
            (.sailorCollar, .daysTogether(90)),
            (.ribbonDress, .daysTogether(240)),
            (.hoodie, .cumulativeHours(270)),
            (.scarf, .cumulativeHours(680)),
            (.overalls, .cumulativeHours(800)),
            (.santaSuit, .event(.christmas)),
            (.snowmanBody, .event(.winter)),
            (.kimonoCollar, .event(.newYear)),
            (.chocolateApron, .event(.valentinesDay)),
            (.whiteDayTuxedo, .event(.whiteDay)),
            (.halloweenCape, .event(.halloween)),
            (.raincoat, .event(.rainySeason)),
            (.yukataCollar, .event(.summerFestival)),
            (.pajamaCollar, .mission("time.overnight10")),
            (.cameraStrap, .mission("memories.photo30")),
            (.angelWings, .plus),
            (.velvetCape, .plus)
        ]
        for (outfit, req) in outfitRequirements {
            items.append(BubbleUnlockItem(
                id: "outfit.\(outfit.rawValue)",
                category: .outfit,
                title: outfit.displayName,
                requirement: req,
                payload: .outfit(outfit)
            ))
        }

        // Eyebrows (none + 1 starter + 3 unlockables = 5)
        let eyebrowRequirements: [(BubbleEyebrows, BubbleUnlockRequirement)] = [
            (.none, .starter),
            (.soft, .starter),
            (.arched, .daysTogether(50)),
            (.thick, .cumulativeHours(100)),
            (.worried, .daysTogether(150))
        ]
        for (eyebrows, req) in eyebrowRequirements {
            items.append(BubbleUnlockItem(
                id: "eyebrows.\(eyebrows.rawValue)",
                category: .eyebrows,
                title: eyebrows.displayName,
                requirement: req,
                payload: .eyebrows(eyebrows)
            ))
        }

        // Facial hair (none + 3 time + 1 event = 5)
        let facialHairRequirements: [(BubbleFacialHair, BubbleUnlockRequirement)] = [
            (.none, .starter),
            (.catWhiskers, .cumulativeHours(75)),
            (.gentlemanMustache, .cumulativeHours(450)),
            (.fullBeard, .cumulativeHours(950)),
            (.santaBeard, .event(.christmas))
        ]
        for (hair, req) in facialHairRequirements {
            items.append(BubbleUnlockItem(
                id: "facialHair.\(hair.rawValue)",
                category: .facialHair,
                title: hair.displayName,
                requirement: req,
                payload: .facialHair(hair)
            ))
        }

        // Eyewear (none + 4 time/day + 2 event + 1 mission = 8)
        let eyewearRequirements: [(BubbleEyewear, BubbleUnlockRequirement)] = [
            (.none, .starter),
            (.roundGlasses, .cumulativeHours(50)),
            (.heartGlasses, .daysTogether(100)),
            (.squareGlasses, .cumulativeHours(350)),
            (.sunglasses, .cumulativeHours(800)),
            (.starGlasses, .event(.partnerBirthday)),
            (.grouchoGlasses, .event(.aprilFools)),
            (.pilotGoggles, .mission("travel.pref10")),
            (.crystalMonocle, .plus)
        ]
        for (eyewear, req) in eyewearRequirements {
            items.append(BubbleUnlockItem(
                id: "eyewear.\(eyewear.rawValue)",
                category: .eyewear,
                title: eyewear.displayName,
                requirement: req,
                payload: .eyewear(eyewear)
            ))
        }

        // Moles (none + 1 starter + 3 unlockables = 5)
        let moleRequirements: [(BubbleMole, BubbleUnlockRequirement)] = [
            (.none, .starter),
            (.underLeftEye, .starter),
            (.underRightEye, .cumulativeHours(1)),
            (.cheek, .daysTogether(1)),
            (.nearMouth, .daysTogether(30))
        ]
        for (mole, req) in moleRequirements {
            items.append(BubbleUnlockItem(
                id: "mole.\(mole.rawValue)",
                category: .mole,
                title: mole.displayName,
                requirement: req,
                payload: .mole(mole)
            ))
        }

        // Makeup (none + 1 starter + 4 progression + 6 event = 12)
        let makeupRequirements: [(BubbleMakeup, BubbleUnlockRequirement)] = [
            (.none, .starter),
            (.rosyCheeks, .starter),
            (.freckles, .cumulativeHours(12)),
            (.glitterTears, .daysTogether(20)),
            (.starStamps, .daysTogether(45)),
            (.goldHighlighter, .cumulativeHours(240)),
            (.milkyWayGlow, .event(.tanabata)),
            (.heartStamps, .event(.valentinesDay)),
            (.sakuraPetals, .event(.spring)),
            (.snowCrystals, .event(.winter)),
            (.pastelConfetti, .event(.easter)),
            (.spookyMoon, .event(.halloween)),
            (.diamondDust, .plus)
        ]
        for (makeup, req) in makeupRequirements {
            items.append(BubbleUnlockItem(
                id: "makeup.\(makeup.rawValue)",
                category: .makeup,
                title: makeup.displayName,
                requirement: req,
                payload: .makeup(makeup)
            ))
        }

        return items
    }()

    public static let starterItemIDs: Set<String> = Set(
        allItems.filter { $0.requirement == .starter }.map(\.id)
    )

    public static let unlockableItems: [BubbleUnlockItem] = allItems.filter { !$0.isNoneSlot }

    public static let nonStarterItems: [BubbleUnlockItem] = allItems.filter { $0.requirement != .starter }

    private static let itemsByID: [String: BubbleUnlockItem] = Dictionary(
        uniqueKeysWithValues: allItems.map { ($0.id, $0) }
    )

    public static func item(for id: String) -> BubbleUnlockItem? {
        itemsByID[id]
    }

    public static func items(in category: BubbleCustomizationCategory) -> [BubbleUnlockItem] {
        allItems.filter { $0.category == category }
    }

    public static func requirement(for color: BubbleColorTheme) -> BubbleUnlockRequirement {
        item(for: "color.\(color.rawValue)")?.requirement ?? .starter
    }

    public static func requirement(for expression: BubbleExpression) -> BubbleUnlockRequirement {
        item(for: "expression.\(expression.rawValue)")?.requirement ?? .starter
    }

    public static func requirement(for ears: BubbleEars) -> BubbleUnlockRequirement {
        item(for: "ears.\(ears.rawValue)")?.requirement ?? .starter
    }

    public static func requirement(for headwear: BubbleHeadwear) -> BubbleUnlockRequirement {
        item(for: "headwear.\(headwear.rawValue)")?.requirement ?? .starter
    }

    public static func requirement(for outfit: BubbleOutfit) -> BubbleUnlockRequirement {
        item(for: "outfit.\(outfit.rawValue)")?.requirement ?? .starter
    }

    public static func requirement(for eyebrows: BubbleEyebrows) -> BubbleUnlockRequirement {
        item(for: "eyebrows.\(eyebrows.rawValue)")?.requirement ?? .starter
    }

    public static func requirement(for facialHair: BubbleFacialHair) -> BubbleUnlockRequirement {
        item(for: "facialHair.\(facialHair.rawValue)")?.requirement ?? .starter
    }

    public static func requirement(for eyewear: BubbleEyewear) -> BubbleUnlockRequirement {
        item(for: "eyewear.\(eyewear.rawValue)")?.requirement ?? .starter
    }

    public static func requirement(for mole: BubbleMole) -> BubbleUnlockRequirement {
        item(for: "mole.\(mole.rawValue)")?.requirement ?? .starter
    }

    public static func requirement(for makeup: BubbleMakeup) -> BubbleUnlockRequirement {
        item(for: "makeup.\(makeup.rawValue)")?.requirement ?? .starter
    }
}
