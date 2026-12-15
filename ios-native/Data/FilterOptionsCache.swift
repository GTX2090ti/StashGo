import Foundation

/// 工作室 / 演员 / 标签选项的进程内缓存（按会话共享）。
///
/// - 三份选项合并进 `allFilterOptions` 的单次 GraphQL 请求；
/// - 并发调用共享同一个请求（单飞），同时打开多个面板不会打多份；
/// - 2 分钟后过期；新建 / 删除实体后 `invalidate()` 立即失效。
actor FilterOptionsCache {
    private var data: FilterOptions?
    private var fetchedAt: Date?
    private var inflight: Task<FilterOptions, Error>?

    private static let ttl: TimeInterval = 120

    func peek() -> FilterOptions? {
        guard let data, let fetchedAt else { return nil }
        return Date.now.timeIntervalSince(fetchedAt) <= Self.ttl ? data : nil
    }

    func load(_ api: StashAPI) async throws -> FilterOptions {
        if let hit = peek() { return hit }
        if let inflight { return try await inflight.value }

        let task = Task { try await api.allFilterOptions() }
        inflight = task
        do {
            let options = try await task.value
            data = options
            fetchedAt = .now
            inflight = nil
            return options
        } catch {
            inflight = nil
            throw error
        }
    }

    /// 强制刷新（新建 / 删除演员、工作室、标签后调用，让下次面板拿到最新数据）。
    func reload(_ api: StashAPI) async throws -> FilterOptions {
        invalidate()
        return try await load(api)
    }

    func invalidate() {
        data = nil
        fetchedAt = nil
    }
}
