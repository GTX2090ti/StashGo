import Foundation
import Observation

/// 插件页状态：只读拉取服务端已安装插件（启停要改服务端 config 并重启）。
@MainActor
@Observable
final class PluginsModel {
    private(set) var plugins: [StashPlugin] = []
    private(set) var isLoading = true
    private(set) var errorMessage = ""
    private(set) var isLoaded = false

    private let api: StashAPI

    init(api: StashAPI) {
        self.api = api
    }

    func load() async {
        isLoading = true
        errorMessage = ""
        defer {
            isLoading = false
            isLoaded = true
        }
        do {
            plugins = try await api.plugins()
        } catch {
            plugins = []
            errorMessage = Self.message(for: error)
        }
    }

    static func message(for error: Error) -> String {
        if let stash = error as? StashError {
            return stash.errorDescription ?? "查询失败"
        }
        return error.localizedDescription
    }
}
