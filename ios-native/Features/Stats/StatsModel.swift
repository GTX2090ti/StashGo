import Foundation
import Observation

/// 统计页状态：一次 `stats` 查询，失败保留可重试的错误文案。
@MainActor
@Observable
final class StatsModel {
    private(set) var stats: LibraryStats?
    private(set) var isLoading = false
    private(set) var errorMessage = ""

    private let api: StashAPI

    init(api: StashAPI) {
        self.api = api
    }

    func load() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }
        do {
            stats = try await api.stats()
        } catch {
            stats = nil
            errorMessage = (error as? StashError)?.errorDescription ?? error.localizedDescription
        }
    }
}
