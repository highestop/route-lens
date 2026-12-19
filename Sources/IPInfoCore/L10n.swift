import Foundation

/// Lightweight localization helper backed by `Bundle.main` (`en.lproj` / `zh-Hans.lproj`).
/// Uses English strings directly as keys/fallbacks so English tests and CLI/SwiftPM runs work out of the box.
public enum L10n {
    public static func t(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }

    public static func f(_ key: String, _ args: CVarArg...) -> String {
        let format = t(key)
        return String(format: format, locale: Locale.current, arguments: args)
    }
}
