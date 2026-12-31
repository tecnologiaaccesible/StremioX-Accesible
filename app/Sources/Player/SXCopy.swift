import Foundation

/// Only tvOS overrides the interface. Audio, subtitles and add-on data keep their own preferences.
enum SXCopy {
    static let key = "stremiox.tv.interfaceLanguage"

    static func usesSpanish(_ option: String, preferred: [String] = Locale.preferredLanguages) -> Bool {
        switch option {
        case "es-ES": return true
        case "en": return false
        default:
            return preferred.first?.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first == "es"
        }
    }

    static var spanish: Bool {
        #if os(tvOS)
        return usesSpanish(UserDefaults.standard.string(forKey: key) ?? "auto")
        #else
        return false
        #endif
    }

    static func text(_ en: String, _ es: String) -> String {
        spanish ? es : en
    }

    static func media(_ type: String) -> String {
        guard spanish else { return type.capitalized }
        switch type.lowercased() {
        case "movie": return "Película"
        case "series": return "Serie"
        case "channel": return "Canal"
        case "tv": return "Televisión"
        case "other": return "Otros"
        default: return type.capitalized
        }
    }
}
