import Foundation
import OurHoursCore
import Testing
import UIKit
@testable import OurHoursiOS

@MainActor
struct LocalizationTests {
    @Test func appAndWidgetProvideBothLanguages() throws {
        let plugins = try #require(Bundle.main.builtInPlugInsURL)
        let widget = try #require(Bundle(url: plugins.appendingPathComponent("OurHoursWidget.appex")))
        for bundle in [Bundle.main, widget] {
            #expect(bundle.developmentLocalization == "ja")
            for language in ["ja", "zh-Hant"] {
                #expect(bundle.localizations.contains(language))
            }
        }
    }

    @Test func permissionCopyIsComplete() throws {
        for language in ["ja", "zh-Hant"] {
            let url = try #require(Bundle.main.url(forResource: "InfoPlist", withExtension: "strings", subdirectory: nil, localization: language))
            let data = try Data(contentsOf: url)
            let strings = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
            let info = try #require(Bundle.main.infoDictionary)
            for key in info.keys where key.hasSuffix("UsageDescription") {
                let value = try #require(strings[key])
                #expect(!value.isEmpty)
                if language == "ja" {
                    #expect(value == info[key] as? String)
                } else {
                    #expect(value.range(of: "[ぁ-んァ-ヶ]", options: .regularExpression) == nil)
                }
            }
        }
    }

    @Test func appAndCoreUseTheSameLanguage() {
        let chinese = Bundle.main.preferredLocalizations.first == "zh-Hant"
        #expect(OHTraditionalChinese == chinese)
        #expect(FoamTheme.duration(3660) == (chinese ? "1 小時 1 分鐘" : "1時間1分"))
        #expect(PlusPlanKind.yearly.title == (chinese ? "年繳方案" : "年間プラン"))
        #expect(PairPlanChecklistKind.todo.displayName == (chinese ? "想做的事" : "やりたいこと"))
        #expect(PairPlanChecklistKind.todo.rawValue == "todo")
        for name in [FoamFont.regularName, FoamFont.mediumName, FoamFont.boldName] {
            #expect(UIFont(name: name, size: 15) != nil)
        }
    }
}
