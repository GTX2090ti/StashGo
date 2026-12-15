import Foundation
import Observation

/// 请求错误的可读文案：`StashError` 自带中文描述，其余用系统描述兜底。
func describeError(_ error: Error) -> String {
    (error as? StashError)?.errorDescription ?? error.localizedDescription
}

/// 资料库实体排序项（key 必须在 Stash 排序器白名单内，否则服务端直接报错）。
struct EntitySortOption: Identifiable, Hashable, Sendable {
    let key: String
    let label: String

    var id: String { key }

    static let performer: [EntitySortOption] = [
        EntitySortOption(key: "name", label: "名称"),
        EntitySortOption(key: "birthdate", label: "出生日期"),
        EntitySortOption(key: "scenes_count", label: "短片数"),
        EntitySortOption(key: "rating", label: "评分"),
        EntitySortOption(key: "created_at", label: "添加时间"),
        EntitySortOption(key: "updated_at", label: "更新时间"),
        EntitySortOption(key: "latest_scene", label: "最近短片")
    ]

    static let studio: [EntitySortOption] = [
        EntitySortOption(key: "name", label: "名称"),
        EntitySortOption(key: "scenes_count", label: "短片数"),
        EntitySortOption(key: "rating", label: "评分"),
        EntitySortOption(key: "created_at", label: "添加时间"),
        EntitySortOption(key: "updated_at", label: "更新时间"),
        EntitySortOption(key: "latest_scene", label: "最近短片")
    ]

    static let group: [EntitySortOption] = [
        EntitySortOption(key: "name", label: "名称"),
        EntitySortOption(key: "date", label: "发行日期"),
        EntitySortOption(key: "scenes_count", label: "短片数"),
        EntitySortOption(key: "rating", label: "评分"),
        EntitySortOption(key: "created_at", label: "添加时间"),
        EntitySortOption(key: "updated_at", label: "更新时间")
    ]

    static let none: [EntitySortOption] = []
}

/// 标签 / 演员 / 工作室 / 集合共用的分页列表模型。
///
/// 与 `SceneListModel` 相同的取舍：刷新时**不清空 items**，详情页返回后
/// 按已加载页数静默重取，配合 `.scrollPosition(id:)` 保持位置。
@MainActor
@Observable
final class EntityListModel<Item: Identifiable & Sendable> where Item.ID == String {
    typealias Fetch = (Int, Int, String?, String, String) async throws -> FindResult<Item>

    let perPage: Int
    let sortOptions: [EntitySortOption]
    private let fetch: Fetch

    private(set) var items: [Item] = []
    private(set) var total = 0
    private(set) var page = 0
    private(set) var hasMore = true
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var errorMessage = ""

    var query = ""
    private(set) var sort: String
    private(set) var direction = "ASC"
    /// 列表顶部的元素 id：切页签 / 返回列表时 SwiftUI 用它恢复位置。
    var topID: String?
    /// 详情 / 表单改过数据；列表重新出现时静默刷新。
    private(set) var isDirty = false

    init(
        perPage: Int,
        sortOptions: [EntitySortOption],
        initialSort: String,
        fetch: @escaping Fetch
    ) {
        self.perPage = perPage
        self.sortOptions = sortOptions
        self.sort = initialSort
        self.fetch = fetch
    }

    // MARK: - 派生

    var sortLabel: String {
        sortOptions.first { $0.key == sort }?.label ?? sort
    }

    var directionLabel: String { L10n.t(direction == "DESC" ? "从新到旧" : "从旧到新") }

    // MARK: - 加载

    func start() async {
        guard items.isEmpty, !isLoading else { return }
        await reload()
    }

    func reload() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await fetch(1, perPage, query, sort, direction)
            items = result.items
            total = result.count
            page = 1
            hasMore = items.count < total
            errorMessage = ""
            isDirty = false
        } catch {
            errorMessage = describeError(error)
            items = []
            total = 0
            page = 0
            hasMore = false
        }
    }

    func loadMore() async {
        guard !isLoadingMore, !isLoading, hasMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let next = page + 1
        do {
            let result = try await fetch(next, perPage, query, sort, direction)
            let known = Set(items.map(\.id))
            items.append(contentsOf: result.items.filter { !known.contains($0.id) })
            total = result.count
            page = next
            hasMore = items.count < total
            errorMessage = ""
        } catch {
            errorMessage = describeError(error)
        }
    }

    /// 倒数第 5 个元素出现时预取下一页。
    func prefetchIfNeeded(current: Item) {
        guard let index = items.firstIndex(where: { $0.id == current.id }) else { return }
        guard index >= items.count - 5 else { return }
        Task { [weak self] in await self?.loadMore() }
    }

    /// 按已加载页数重取，保留列表长度与滚动位置。
    func refreshKeepingPosition() async {
        guard !isLoading, !isLoadingMore else { return }
        let covered = max(1, Int(ceil(Double(items.count) / Double(perPage))))
        var merged: [Item] = []
        var newTotal = total
        do {
            for pageNo in 1...covered {
                let result = try await fetch(pageNo, perPage, query, sort, direction)
                newTotal = result.count
                merged.append(contentsOf: result.items)
                if result.items.count < perPage { break }
            }
            items = merged
            total = newTotal
            page = max(1, Int(ceil(Double(merged.count) / Double(perPage))))
            hasMore = items.count < total
            errorMessage = ""
            isDirty = false
        } catch {
            // 静默刷新失败不打断浏览，保留旧列表。
        }
    }

    func markDirty() {
        isDirty = true
    }

    /// 列表重新出现时调用：只有脏标记才刷新。
    func refreshIfNeeded() async {
        guard isDirty else { return }
        await refreshKeepingPosition()
    }

    // MARK: - 排序 / 搜索

    func setSort(_ key: String) async {
        guard key != sort else { return }
        sort = key
        await reload()
    }

    func toggleDirection() async {
        direction = direction == "DESC" ? "ASC" : "DESC"
        await reload()
    }

    func submitSearch() async {
        await reload()
    }

    func clearSearch() async {
        guard !query.isEmpty else { return }
        query = ""
        await reload()
    }
}
