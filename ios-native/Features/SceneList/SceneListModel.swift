import Foundation
import Observation

/// 短片列表状态：分页、搜索、排序、筛选、多选与批量入口。
///
/// 「返回保持位置」的做法与 Flutter 版不同：**不清空 items**。
/// 详情页改完只做静默刷新（按当前已加载页数重新取一遍），列表元素 id 基本不变，
/// SwiftUI 的滚动位置自然保持；只有排序 / 筛选 / 搜索变化才回到顶部。
@MainActor
@Observable
final class SceneListModel {
    enum Mode: Sendable {
        case all
        case favorites
    }

    static let perPage = 60
    /// 最后 5 个元素出现时预取下一页。
    static let prefetchDistance = 5

    let mode: Mode
    private let api: StashAPI
    private let search: SceneSearch
    private let filterOptions: FilterOptionsCache
    private let batch: BatchTaskCenter
    private let metrics: LaunchMetrics

    private(set) var items: [Scene] = []
    private(set) var total = 0
    private(set) var page = 0
    private(set) var hasMore = true
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    /// 下拉刷新 / 静默刷新进行中：与 `isLoading` / `isLoadingMore` 互斥，避免同一屏叠两套请求。
    private(set) var isRefreshing = false
    /// 重载代次：`loadMore` 落地前比对，丢弃「重载前发出、重载后才回来」的旧追加。
    private var generation = 0
    private(set) var errorMessage = ""

    var query = ""
    private(set) var sort = "date"
    private(set) var direction = "DESC"
    private(set) var filter = SceneFilter()

    var isSelecting = false
    var selected: Set<String> = []

    /// 详情 / 编辑页改过数据；返回列表时做一次静默刷新（不清空、不跳顶）。
    private(set) var hasPendingRefresh = false
    /// 非静默重载（排序 / 筛选 / 搜索变化）自增，视图据此把滚动位置拉回顶部。
    private(set) var reloadToken = 0

    var toastMessage: String?
    var toastIsError = false

    init(
        mode: Mode,
        api: StashAPI,
        search: SceneSearch,
        filterOptions: FilterOptionsCache,
        batch: BatchTaskCenter,
        metrics: LaunchMetrics
    ) {
        self.mode = mode
        self.api = api
        self.search = search
        self.filterOptions = filterOptions
        self.batch = batch
        self.metrics = metrics
    }

    // MARK: - 派生

    var title: String {
        let base = L10n.t(mode == .favorites ? "收藏" : "短片")
        return total > 0 ? "\(base) (\(total))" : base
    }

    var selectedScenes: [Scene] {
        items.filter { selected.contains($0.id) }
    }

    var allSelectedOrganized: Bool {
        let picked = selectedScenes
        return !picked.isEmpty && picked.allSatisfy(\.organized)
    }

    var filterSummary: String {
        let count = filter.activeCount
        return count > 0 ? L10n.t("筛选 ({count})", ["count": count]) : L10n.t("筛选")
    }

    var sortLabel: String { SceneSortOption.label(for: sort) }

    var directionLabel: String { L10n.t(direction == "DESC" ? "从新到旧" : "从旧到新") }

    // MARK: - 加载

    func start() async {
        guard items.isEmpty, !isLoading else { return }
        await reload()
    }

    /// 排序 / 筛选 / 搜索变化后的重载：清空列表并回到顶部（与 Flutter 一致）。
    func reload() async {
        guard !isLoading, !isRefreshing else { return }
        isLoading = true
        defer { isLoading = false }
        generation += 1
        do {
            let result = try await fetchPage(1)
            items = result.items
            total = result.count
            page = 1
            hasMore = items.count < total
            errorMessage = ""
            hasPendingRefresh = false
            reloadToken += 1
            metrics.markFirstPage()
        } catch {
            errorMessage = Self.message(for: error)
            items = []
            total = 0
            page = 0
            hasMore = false
        }
    }

    func loadMore() async {
        guard !isLoadingMore, !isLoading, !isRefreshing, hasMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let token = generation
        let next = page + 1
        do {
            let result = try await fetchPage(next)
            // 请求期间发生过重载 / 下拉刷新：这一页属于旧列表，直接丢弃。
            guard token == generation else { return }
            let known = Set(items.map(\.id))
            items.append(contentsOf: result.items.filter { !known.contains($0.id) })
            total = result.count
            page = next
            hasMore = items.count < total
            errorMessage = ""
        } catch {
            guard token == generation else { return }
            errorMessage = Self.message(for: error)
        }
    }

    /// 最后 5 个元素出现时预取下一页。
    func prefetchIfNeeded(current: Scene) {
        guard let index = items.firstIndex(where: { $0.id == current.id }) else { return }
        guard index >= items.count - Self.prefetchDistance else { return }
        Task { [weak self] in await self?.loadMore() }
    }

    /// 下拉刷新：**只重取首屏并原地替换**，已加载的后续页与滚动位置都保留。
    ///
    /// 与 `reload()` 的分工：
    /// - `reload()` 用于排序 / 筛选 / 搜索变化，清空后重建，并自增 `reloadToken` 回到顶部；
    /// - 这里**不清空 `items`、不自增 `reloadToken`**，失败也不清空，
    ///   `ForEach` 的 id 绝大多数不变，卡片是被复用更新而不是整屏新建。
    func pullToRefresh() async {
        guard !isLoading, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        generation += 1
        let token = generation
        // 用户主动下拉：先丢掉合并搜索的 60 秒缓存，否则「刷新」会拿回同一份旧结果。
        await search.invalidate()
        do {
            let result = try await fetchPage(1)
            guard token == generation else { return }
            let freshIDs = Set(result.items.map(\.id))
            // 首屏之后已加载的部分原样保留，避免为了刷新第一屏把整屏卡片和图片状态丢掉；
            // 尾页可能因为服务端总数变小而失效，按新总数截断。
            let tailLimit = max(0, result.count - result.items.count)
            let tail = items
                .dropFirst(min(items.count, Self.perPage))
                .filter { !freshIDs.contains($0.id) }
                .prefix(tailLimit)
            items = result.items + tail
            total = result.count
            // 用整除而不是向上取整：让下一页与已有内容重叠，重复项会被 loadMore 去重，
            // 避免尾页被截断后跳过若干条。
            page = max(1, items.count / Self.perPage)
            hasMore = items.count < total
            errorMessage = ""
            // 只刷新了首屏，不动 `hasPendingRefresh`：详情页改过后面几页仍需一次整段静默刷新。
        } catch {
            // 刷新失败保留旧内容，只提示：下拉一次不该把整屏清空。
            guard token == generation else { return }
            showToast(Self.message(for: error), isError: true)
        }
    }

    /// 静默刷新：**保留已加载的条数与滚动位置**，详情 / 编辑写回后调用。
    func refreshKeepingPosition() async {
        guard !isLoading, !isLoadingMore, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        generation += 1
        let coveredPages = max(1, Int(ceil(Double(items.count) / Double(Self.perPage))))
        var merged: [Scene] = []
        var newTotal = total
        do {
            for pageNo in 1...coveredPages {
                let result = try await fetchPage(pageNo)
                newTotal = result.count
                merged.append(contentsOf: result.items)
                if result.items.count < Self.perPage { break }
            }
            items = merged
            total = newTotal
            page = max(1, Int(ceil(Double(merged.count) / Double(Self.perPage))))
            hasMore = items.count < total
            errorMessage = ""
            hasPendingRefresh = false
            // 不在这里 invalidate：刚取到的这几页已经写进合并搜索缓存，
            // 清掉会让下一次 loadMore 把同样的请求再发一遍。
        } catch {
            // 静默刷新失败不打断阅读，保留旧列表。
        }
    }

    func markDirty() {
        hasPendingRefresh = true
    }

    /// 导航栈回到根部时调用：只有脏标记才刷新。
    func refreshIfNeeded() async {
        guard hasPendingRefresh else { return }
        await refreshKeepingPosition()
    }

    /// 后台批量任务完成后的静默刷新。
    func handleBatchCompletion() async {
        await refreshKeepingPosition()
    }

    private func fetchPage(_ page: Int) async throws -> FindResult<Scene> {
        var effective = filter
        // 收藏页模式：锁定 organized=true，但筛选面板的角标不把它算作用户条件。
        if mode == .favorites { effective.organized = true }

        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !term.isEmpty {
            return try await search.search(
                term: term,
                page: page,
                perPage: Self.perPage,
                sort: sort,
                direction: direction,
                filter: effective.isEmpty ? nil : effective
            )
        }
        return try await api.findScenes(
            page: page,
            perPage: Self.perPage,
            q: nil,
            sort: sort,
            direction: direction,
            filter: effective.isEmpty ? nil : effective
        )
    }

    // MARK: - 排序 / 筛选 / 搜索

    func setSort(_ key: String) async {
        guard key != sort else { return }
        sort = key
        await reload()
    }

    func toggleDirection() async {
        direction = direction == "DESC" ? "ASC" : "DESC"
        await reload()
    }

    func apply(_ newFilter: SceneFilter) async {
        filter = newFilter
        await reload()
    }

    func submitSearch() async {
        await reload()
    }

    /// 清空搜索词时立刻恢复完整列表（与 Flutter 的清空按钮一致）。
    func clearSearch() async {
        guard !query.isEmpty else { return }
        query = ""
        await reload()
    }

    // MARK: - 多选

    func toggleSelection(_ id: String) {
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
    }

    func toggleSelectAll() {
        if selected.count == items.count {
            selected.removeAll()
        } else {
            selected = Set(items.map(\.id))
        }
    }

    func exitSelection() {
        isSelecting = false
        selected.removeAll()
    }

    func toggleSelectionMode() {
        if isSelecting {
            exitSelection()
        } else {
            isSelecting = true
        }
    }

    // MARK: - 单项写回

    func toggleFavorite(_ scene: Scene) async {
        let target = !scene.organized
        do {
            try await api.updateScene(id: scene.id, fields: ["organized": .bool(target)])
            if let index = items.firstIndex(where: { $0.id == scene.id }) {
                items[index] = items[index].applying(organized: target)
            }
            await search.invalidate()
        } catch {
            showToast(Self.message(for: error), isError: true)
        }
    }

    // MARK: - 批量

    func batchFavorite(_ target: Bool) {
        let ids = Array(selected)
        guard !ids.isEmpty else { return }
        enqueueBulk(
            title: target
                ? L10n.t("收藏 · {count} 个短片", ["count": ids.count])
                : L10n.t("取消收藏 · {count} 个短片", ["count": ids.count]),
            ids: ids,
            fields: SceneBatch.favorites(target)
        )
    }

    func batchRating(_ value: Int) {
        let ids = Array(selected)
        guard !ids.isEmpty else { return }
        enqueueBulk(
            title: value > 0
                ? L10n.t("设置评分 · {count} 个短片", ["count": ids.count])
                : L10n.t("清除评分 · {count} 个短片", ["count": ids.count]),
            ids: ids,
            fields: SceneBatch.rating(value)
        )
    }

    func batchTags(_ tagIDs: [String], add: Bool) {
        let ids = Array(selected)
        guard !ids.isEmpty, !tagIDs.isEmpty else { return }
        enqueueBulk(
            title: add
                ? L10n.t("添加标签 · {count} 个短片", ["count": ids.count])
                : L10n.t("移除标签 · {count} 个短片", ["count": ids.count]),
            ids: ids,
            fields: SceneBatch.tags(tagIDs, add: add)
        )
    }

    func batchPerformers(_ performerIDs: [String]) {
        guard !performerIDs.isEmpty else { return }
        let targets = SceneBatch.targetsMissingPerformers(selectedScenes, performerIDs: Set(performerIDs))
        guard !targets.isEmpty else {
            showToast("所选短片都已含这些演员，无需添加")
            return
        }
        enqueueBulk(
            title: L10n.t("添加演员 · {count} 个短片", ["count": targets.count]),
            ids: targets,
            fields: SceneBatch.performers(performerIDs)
        )
    }

    func batchStudio(_ studioID: String) {
        let targets = SceneBatch.targetsMissingStudio(selectedScenes)
        guard !targets.isEmpty else {
            showToast("所选短片都已有工作室，无需设置")
            return
        }
        enqueueBulk(
            title: L10n.t("设置工作室 · {count} 个短片", ["count": targets.count]),
            ids: targets,
            fields: SceneBatch.studio(studioID)
        )
    }

    func batchGroups(_ groupIDs: [String]) {
        let ids = Array(selected)
        guard !ids.isEmpty, !groupIDs.isEmpty else { return }
        enqueueBulk(
            title: L10n.t("加入集合 · {count} 个短片", ["count": ids.count]),
            ids: ids,
            fields: SceneBatch.groups(groupIDs)
        )
    }

    /// 批量标记已看：没有批量接口，逐个加播放记录（4 路并发）。
    func batchMarkPlayed() {
        let ids = Array(selected)
        guard !ids.isEmpty else { return }
        let api = api
        batch.enqueue(
            title: L10n.t("标记已看 · {count} 个短片", ["count": ids.count]),
            total: ids.count
        ) { context in
            await SceneBatch.markPlayed(api: api, ids: ids, context: context)
        }
        leaveBatchToBackground()
    }

    /// 批量补生成封面：服务端后台任务，只补缺失（对齐 Flutter 列表多选的「生成封面」）。
    func batchGenerateCovers() {
        let ids = Array(selected)
        guard !ids.isEmpty else { return }
        Task {
            do {
                try await api.generateCovers(sceneIDs: ids)
                showToast("已提交生成封面任务，可到「Stash 任务」查看进度")
                exitSelection()
            } catch {
                showToast(L10n.t("生成封面失败：{error}", ["error": Self.message(for: error)]), isError: true)
            }
        }
    }

    /// 批量选择需要的选项；失败时给出可读提示。
    func loadFilterOptions() async -> FilterOptions? {
        do {
            return try await filterOptions.load(api)
        } catch {
            showToast(L10n.t("加载筛选选项失败：{error}", ["error": Self.message(for: error)]), isError: true)
            return nil
        }
    }

    func loadGroups() async -> [SceneGroup] {
        do {
            return try await api.findGroups().items
        } catch {
            showToast(L10n.t("加载集合失败：{error}", ["error": Self.message(for: error)]), isError: true)
            return []
        }
    }

    private func enqueueBulk(title: String, ids: [String], fields: [String: JSONValue]) {
        guard !ids.isEmpty else { return }
        let api = api
        batch.enqueue(title: title, total: ids.count) { context in
            await SceneBatch.applyFields(api: api, ids: ids, fields: fields, context: context)
        }
        leaveBatchToBackground()
    }

    /// 任务已排队：立刻退出多选，进度交给右上角的后台任务按钮。
    private func leaveBatchToBackground() {
        exitSelection()
        showToast("已转入后台执行，可在右上角查看进度")
    }

    // MARK: - 提示

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
    }

    /// 把 StashError 转成可读文案；非 StashError 只在 debug 下暴露原文。
    static func message(for error: Error) -> String {
        if let stash = error as? StashError {
            return stash.errorDescription ?? "操作失败"
        }
        return error.localizedDescription
    }
}
