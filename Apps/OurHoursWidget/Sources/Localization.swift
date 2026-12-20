import OurHoursWidgetShared

// Resolve the app's chosen language, including the per-app override in Settings.
nonisolated let OHTraditionalChinese = CoreLocalization.usesTraditionalChinese

nonisolated func OHText(_ japanese: @autoclosure () -> String, _ traditionalChinese: @autoclosure () -> String) -> String {
    OHTraditionalChinese ? traditionalChinese() : japanese()
}
