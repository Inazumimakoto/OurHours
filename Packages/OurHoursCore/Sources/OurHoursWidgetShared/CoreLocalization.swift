import Foundation

/// Use the app or widget's resolved language. The device region only controls
/// formatting and must not change which language is shown.
public enum CoreLocalization {
    public static let usesTraditionalChinese = isTraditionalChinese(Bundle.main.preferredLocalizations.first)

    package static func isTraditionalChinese(_ identifier: String?) -> Bool {
        guard let identifier else { return false }
        let language = Locale.Language(identifier: identifier)
        return language.languageCode == "zh" && language.script == "Hant"
    }
}

/// Keep both variants together for model labels shared between the app and widget.
/// Evaluate only the selected interpolation. Saved values and IDs are never translated.
package func coreText(_ japanese: @autoclosure () -> String, _ traditionalChinese: @autoclosure () -> String) -> String {
    CoreLocalization.usesTraditionalChinese ? traditionalChinese() : japanese()
}
