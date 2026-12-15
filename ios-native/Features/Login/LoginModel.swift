import Foundation
import Observation

/// 登录页状态：输入、测试、错误提示。
///
/// 只有一个动作「连接」：先探测版本号，成功才落盘档案——避免存进一份连不上的配置，
/// 让主界面卡在无数据的空态里。
@MainActor
@Observable
final class LoginModel {
    enum Phase: Equatable {
        case idle
        case testing
        case succeeded(version: String)
        case failed(message: String)
    }

    var serverName = "我的服务器"
    var lanURL = ""
    var wanURL = ""
    var apiKey = ""
    private(set) var phase: Phase = .idle
    private(set) var latencyMs: Int?

    private let container: AppContainer

    init(container: AppContainer) {
        self.container = container
    }

    var canSubmit: Bool {
        !lanURL.trimmingCharacters(in: .whitespaces).isEmpty
            || !wanURL.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var isBusy: Bool { phase == .testing }

    func connect() async {
        guard canSubmit else {
            phase = .failed(message: "请填写内网或外网地址")
            return
        }
        phase = .testing
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let draft = ServerProfile(
            name: serverName,
            lanURL: URLNormalizer.base(lanURL),
            wanURL: URLNormalizer.base(wanURL)
        )

        do {
            let result = try await container.probe(profile: draft, apiKey: key)
            try container.settings.saveProfile(
                name: serverName,
                lanURL: lanURL,
                wanURL: wanURL,
                apiKey: key
            )
            container.settings.noteSwitch(
                reason: L10n.t("登录验证通过（{slot}）", ["slot": result.slot.label]),
                latencyMs: result.latencyMs
            )
            latencyMs = result.latencyMs
            phase = .succeeded(version: result.version)
        } catch {
            latencyMs = nil
            phase = .failed(message: Self.readableMessage(for: error))
        }
    }

    private static func readableMessage(for error: Error) -> String {
        guard let stash = error as? StashError else {
            return error.localizedDescription
        }
        if stash.isUnauthorized {
            return "API Key 无效（401/403）。请到 Stash 的 Settings → Security 复制一个新的 API Key。"
        }
        return stash.errorDescription ?? "连接失败"
    }
}
