import Foundation

/// 界面语言偏好。取值与 Flutter 版 `AppLanguage` 一致（`system` / `zh` / `en` / `ja`），
/// 便于两版共用一份 UserDefaults 对照。
enum AppLanguage: String, Codable, Sendable, CaseIterable, Identifiable {
    case system
    case zh
    case en
    case ja

    var id: String { rawValue }

    /// 语言名始终用该语言自己的写法（Flutter 的 `L10n.languageName`）。
    var nativeName: String {
        switch self {
        case .system: return "跟随系统"
        case .zh: return "简体中文"
        case .en: return "English"
        case .ja: return "日本語"
        }
    }

    /// `nil` 表示跟随系统，交给 `L10n.systemLocale` 解析。
    var locale: Locale? {
        switch self {
        case .system: return nil
        case .zh: return Locale(identifier: "zh-Hans-CN")
        case .en: return Locale(identifier: "en-US")
        case .ja: return Locale(identifier: "ja-JP")
        }
    }
}
