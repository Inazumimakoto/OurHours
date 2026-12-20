import Foundation
import OurHoursWidgetShared
import Testing
@testable import OurHoursCore

struct CoreLocalizationTests {
    @Test func resolvesTraditionalChineseByLanguageAndScript() {
        for language in ["zh-Hant", "zh-Hant-HK", "zh_TW", "zh-HK", "zh-MO"] {
            #expect(CoreLocalization.isTraditionalChinese(language))
        }
        for language in ["ja", "ja-TW", "en-HK", "zh-Hans", "zh-Hans-TW", "zh-CN"] {
            #expect(!CoreLocalization.isTraditionalChinese(language))
        }
        #expect(!CoreLocalization.isTraditionalChinese(nil))
    }

    @Test func localizedCatalogLabelsKeepTheSameIdentifiers() {
        let chinese = CoreLocalization.usesTraditionalChinese
        #expect(BubbleColorTheme.skyBlue.id == "skyBlue")
        #expect(BubbleColorTheme.skyBlue.displayName == (chinese ? "天空藍" : "みずいろ"))
        #expect(PairMissionCatalog.definition(for: "time.met1")?.title == (chinese ? "故事的起點" : "はじまりの日"))
        let wish = PairWishPresetCatalog.presets.first { $0.id == "outing.aquarium" }
        #expect(wish?.title == (chinese ? "晚上一起去水族館" : "夜の水族館に行く"))
        let month = CoupleRecapPeriod.month(year: 2026, month: 12)
        #expect(month.id == "month:2026-12")
        #expect(month.subtitle == (chinese ? "12月的兩人回顧" : "12月のふたりレポート"))
        #expect(WidgetSharedSnapshot.placeholder.nextPlan?.title == (chinese ? "一起去賞楓" : "紅葉を見に行く"))
    }

    @Test func wishPresetsRecognizeTitlesSavedByEitherPartner() throws {
        let preset = try #require(PairWishPresetCatalog.presets.first { $0.id == "outing.aquarium" })
        #expect(preset.matchesTitle(in: ["夜の水族館に行く"]))
        #expect(preset.matchesTitle(in: ["晚上一起去水族館"]))
        #expect(!preset.matchesTitle(in: ["夜の水族館に行く！", "晚上一起去水族館拍照"]))
        let custom = PairWishPreset(id: "custom", title: "いつか、台北へ", category: .travel)
        #expect(custom.matchesTitle(in: ["いつか、台北へ"]))
        #expect(custom.title == "いつか、台北へ")
    }

    @Test func localizedPrefecturesKeepJapaneseAddressMatchingAndCacheNames() {
        for (code, japanese, traditional) in [
            ("09", "栃木県", "櫪木縣"),
            ("22", "静岡県", "靜岡縣"),
            ("34", "広島県", "廣島縣"),
            ("36", "徳島県", "德島縣"),
            ("46", "鹿児島県", "鹿兒島縣"),
            ("47", "沖縄県", "沖繩縣")
        ] {
            #expect(JapanPrefecture.byCode[code]?.name == (CoreLocalization.usesTraditionalChinese ? traditional : japanese))
            #expect(JapanPrefecture.detect(fromAddressText: japanese)?.code == code)
            #expect(JapanPrefecture.detect(fromAddressText: traditional)?.code == code)
        }
        #expect(MapRegionCatalog.localizedJapaneseCountryName(forCountryCode: "FR") == "フランス")
        #expect(MapRegionCatalog.localizedCountryName(forCountryCode: "FR") == (CoreLocalization.usesTraditionalChinese ? "法國" : "フランス"))
    }
}
