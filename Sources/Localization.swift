import Combine
import Foundation

enum LanguagePreference: String, CaseIterable {
    case system
    case chinese = "zh-Hans"
    case english = "en"

    var resolvedEnglish: Bool {
        switch self {
        case .chinese: return false
        case .english: return true
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh"
            return !preferred.hasPrefix("zh")
        }
    }
}

final class AppLanguage: ObservableObject {
    static let storageKey = "appLanguage"
    static let shared = AppLanguage()

    @Published var preference: LanguagePreference {
        didSet {
            guard preference != oldValue else { return }
            if preference == .system {
                UserDefaults.standard.removeObject(forKey: Self.storageKey)
            } else {
                UserDefaults.standard.set(preference.rawValue, forKey: Self.storageKey)
            }
            onChange?()
        }
    }

    var onChange: (() -> Void)?
    var isEnglish: Bool { preference.resolvedEnglish }

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.storageKey)
        preference = saved.flatMap(LanguagePreference.init(rawValue:)) ?? .system
    }

    func reset() {
        UserDefaults.standard.removeObject(forKey: Self.storageKey)
        preference = .system
    }
}

func L(_ zh: String, _ en: String) -> String {
    AppLanguage.shared.isEnglish ? en : zh
}
