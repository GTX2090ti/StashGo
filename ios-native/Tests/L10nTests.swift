import Foundation
import Testing
@testable import StashGo

/// M6 文案层：语言解析、查表与回退。
struct L10nTests {
    @Test("system 跟随设备语言，非中 / 日回落英文")
    func effectiveCodeFollowsDevice() {
        #expect(L10n.effectiveCode(.zh, deviceLanguageCode: "en") == "zh")
        #expect(L10n.effectiveCode(.en, deviceLanguageCode: "zh") == "en")
        #expect(L10n.effectiveCode(.ja, deviceLanguageCode: "en") == "ja")
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "zh-Hans") == "zh")
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "ja-JP") == "ja")
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "fr-FR") == "en")
        #expect(L10n.effectiveCode(.system, deviceLanguageCode: "en-US") == "en")
    }

    @Test("已收录文案按语言翻译，未收录原样返回中文")
    func translateFallsBackToSource() {
        #expect(L10n.t("设置", .zh) == "设置")
        #expect(L10n.t("设置", .en) == "Settings")
        #expect(L10n.t("设置", .ja) == "設定")
        #expect(L10n.t("安全模式", .en) == "Safe Mode")
        // 未收录：中文与英文都返回原文，不出现空文本
        #expect(L10n.t("某条还没翻译的文案", .en) == "某条还没翻译的文案")
        #expect(L10n.t("某条还没翻译的文案", .ja) == "某条还没翻译的文案")
    }

    @Test("语言名：三种语言用自己的写法，system 跟随界面语言")
    func languageNames() {
        #expect(L10n.languageName(.zh, preference: .en) == "简体中文")
        #expect(L10n.languageName(.en, preference: .zh) == "English")
        #expect(L10n.languageName(.ja, preference: .en) == "日本語")
        #expect(L10n.languageName(.system, preference: .zh) == "跟随系统")
        #expect(L10n.languageName(.system, preference: .en) == "System")
        #expect(L10n.languageName(.system, preference: .ja) == "システム")
    }

    @Test("语言偏好值是稳定的 rawValue，便于两版共用 UserDefaults")
    func rawValuesAreStable() {
        #expect(AppLanguage.allCases.map(\.rawValue) == ["system", "zh", "en", "ja"])
        #expect(AppLanguage(rawValue: "ja") == .ja)
        #expect(AppLanguage.system.locale == nil)
        #expect(AppLanguage.zh.locale?.identifier == "zh-Hans-CN")
    }
}
