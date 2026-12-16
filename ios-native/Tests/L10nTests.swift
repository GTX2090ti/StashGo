import Foundation
import Testing
@testable import StashGo

/// M6 文案层：语言解析、查表与回退。
struct L10nTests {
    @Test("system 跟随设备语言，中文（含繁体）/ 日文之外回落英文")
    func effectiveCodeFollowsDevice() {
        #expect(L10n.effectiveCode(.zh, deviceLanguageCode: "en") == "zh")
        #expect(L10n.effectiveCode(.en, deviceLanguageCode: "zh") == "en")
        #expect(L10n.effectiveCode(.ja, deviceLanguageCode: "en") == "ja")
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "zh-Hans") == "zh")
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "zh-Hans-CN") == "zh")
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "zh-Hant-TW") == "zh")
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "ja-JP") == "ja")
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "en-US") == "en")
        // 非中 / 日一律回落英文（与 Flutter 的 effectiveCode 一致，已写进 README）
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "fr-FR") == "en")
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "de") == "en")
    }

    /// v0.1.0 的回归：包内只有 en / ja 的 lproj 时，中文设备的 `Locale.current`
    /// 会被 iOS 解析成 en（开发区域），旧实现据此把界面整体退回英文。
    /// 现在必须从设备偏好列表取值，中文设备解析出中文。
    @Test("中文设备解析出中文，不受包内 lproj 影响")
    func chineseDeviceResolvesToChinese() {
        #expect(!L10n.deviceLanguageCode.isEmpty)
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: L10n.deviceLanguageCode)
                == L10n.effectiveCode(.system))
        if L10n.deviceLanguageCode.lowercased().hasPrefix("zh") {
            #expect(L10n.effectiveCode(.system) == "zh")
            #expect(L10n.t("设置", .system) == "设置")
        }
    }

    @Test("界面 Locale 与生效语言一致，system 不再直接用 Locale.current")
    func systemLocaleMatchesEffectiveLanguage() {
        #expect(L10n.locale(forCode: "zh").identifier.hasPrefix("zh"))
        #expect(L10n.locale(forCode: "ja").identifier.hasPrefix("ja"))
        #expect(L10n.locale(forCode: "en").identifier.hasPrefix("en"))
        #expect(L10n.locale(forCode: "fr").identifier.hasPrefix("en"))
        #expect(L10n.systemLocale.identifier
                == L10n.locale(forCode: L10n.effectiveCode(.system)).identifier)
    }

    @Test("已收录文案按语言翻译，未收录原样返回中文")
    func translateFallsBackToSource() {
        #expect(L10n.t("设置", .zh) == "设置")
        #expect(L10n.t("设置", .en) == "Settings")
        #expect(L10n.t("设置", .ja) == "設定")
        // Flutter 全量导入的条目（M6 之前没有）
        #expect(L10n.t("评分", .en) == "Rating")
        #expect(L10n.t("已经到底了", .en) == "No more results")
        #expect(L10n.t("评分", .ja) == "評価")
        // 原生独有条目（锁屏 / 日志）
        #expect(L10n.t("已锁定", .en) == "Locked")
        #expect(L10n.t("网络日志", .ja) == "ネットワークログ")
        // 未收录：中文与英文都返回原文，不出现空文本
        #expect(L10n.t("某条还没翻译的文案", .en) == "某条还没翻译的文案")
        #expect(L10n.t("某条还没翻译的文案", .ja) == "某条还没翻译的文案")
    }

    @Test("文案全量：覆盖 Flutter 的 695 条并追加原生条目")
    func catalogCoversFlutterStrings() {
        // 695 条 Flutter 文案 + 49 条原生独有（锁屏 / 隐私 / 日志 / 性能）
        #expect(L10n.stringCount >= 695)
        // Flutter 里高频且结构复杂的几条必须在表里（键与 Flutter 原文逐字一致）
        for key in ["保存失败：{error}", " · 不可达", "已标记已看（{count} 次）", "Stash-box（用当前演员名字搜索）"] {
            #expect(L10n.t(key, .en) != key, "missing en translation for \(key)")
            #expect(L10n.t(key, .ja) != key, "missing ja translation for \(key)")
        }
    }

    @Test("插值文案：按语言替换 {key}，支持多个参数")
    func interpolationReplacesAllArguments() {
        #expect(L10n.t("已选 {count} 个", .zh, ["count": 3]) == "已选 3 个")
        #expect(L10n.t("已选 {count} 个", .en, ["count": 3]) == "3 selected")
        #expect(L10n.t("已选 {count} 个", .ja, ["count": 3]) == "3 件選択中")
        #expect(L10n.t("重复组 {index}（{count} 个短片）", .en, ["index": 2, "count": 5])
            == "Duplicate group 2 (5 scenes)")
        #expect(L10n.t("{h} 小时 {m} 分", .en, ["h": 1, "m": 30]) == "1h 30m")
    }

    @Test("插值文案：缺参保留占位符，未收录模板按中文原样替换")
    func interpolationKeepsMissingPlaceholder() {
        #expect(L10n.t("已选 {count} 个", .en, [:]) == "{count} selected")
        #expect(L10n.t("未收录 {value}", .en, ["value": "x"]) == "未收录 x")
        #expect(L10n.t("已选 {count} 个", .zh) == "已选 {count} 个")
    }

    @Test("语言名：三种语言用自己的写法，system 跟随界面语言")
    func languageNames() {
        #expect(L10n.languageName(.zh, preference: .en) == "简体中文")
        #expect(L10n.languageName(.en, preference: .zh) == "English")
        #expect(L10n.languageName(.ja, preference: .en) == "日本語")
        #expect(L10n.languageName(.system, preference: .zh) == "跟随系统")
        // 与 Flutter translations_en / translations_ja 的「跟随系统」逐字一致
        #expect(L10n.languageName(.system, preference: .en) == "Follow system")
        #expect(L10n.languageName(.system, preference: .ja) == "システムに従う")
    }

    @Test("语言偏好值是稳定的 rawValue，便于两版共用 UserDefaults")
    func rawValuesAreStable() {
        #expect(AppLanguage.allCases.map(\.rawValue) == ["system", "zh", "en", "ja"])
        #expect(AppLanguage(rawValue: "ja") == .ja)
        #expect(AppLanguage.system.locale == nil)
        #expect(AppLanguage.zh.locale?.identifier == "zh-Hans-CN")
    }
}
