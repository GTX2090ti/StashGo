import Foundation
import Observation

/// 演员 / 工作室 / 标签 / 集合详情共用的加载与写回模型。
///
/// 只负责「取详情、改收藏、删除」三件事；具体字段展示由各详情页决定。
/// 已有内容时静默刷新（不切回加载态），避免把下面的关联短片网格整块销毁。
@MainActor
@Observable
final class LibraryDetailModel<Item: Sendable> {
    private(set) var item: Item?
    private(set) var isLoading = false
    private(set) var isBusy = false
    private(set) var errorMessage = ""

    var toastMessage: String?
    var toastIsError = false

    private let loader: () async throws -> Item?
    private let favoriteWriter: ((Item, Bool) async throws -> Void)?
    private let deleter: ((Item) async throws -> Void)?
    private let favoriteState: ((Item) -> Bool)?

    init(
        loader: @escaping () async throws -> Item?,
        favoriteState: ((Item) -> Bool)? = nil,
        favoriteWriter: ((Item, Bool) async throws -> Void)? = nil,
        deleter: ((Item) async throws -> Void)? = nil
    ) {
        self.loader = loader
        self.favoriteState = favoriteState
        self.favoriteWriter = favoriteWriter
        self.deleter = deleter
    }

    var canFavorite: Bool { favoriteState != nil && favoriteWriter != nil }
    var canDelete: Bool { deleter != nil }
    var isFavorite: Bool {
        guard let item, let favoriteState else { return false }
        return favoriteState(item)
    }

    func load() async {
        if item == nil { isLoading = true }
        defer { isLoading = false }
        do {
            let loaded = try await loader()
            if let loaded {
                item = loaded
                errorMessage = ""
            } else if item == nil {
                errorMessage = "加载失败"
            }
        } catch {
            errorMessage = describeError(error)
        }
    }

    /// 切换收藏；成功后重新拉详情，收藏按钮状态以服务端为准。
    func toggleFavorite() async {
        guard let item, let favoriteState, let favoriteWriter else { return }
        let target = !favoriteState(item)
        isBusy = true
        defer { isBusy = false }
        do {
            try await favoriteWriter(item, target)
            await load()
            showToast(target ? L10n.t("已收藏") : L10n.t("已取消收藏"))
        } catch {
            showToast(L10n.t("操作失败：{error}", ["error": describeError(error)]), isError: true)
        }
    }

    /// 删除；返回 true 表示服务端已删除，调用方负责返回上一页。
    func delete() async -> Bool {
        guard let item, let deleter else { return false }
        isBusy = true
        defer { isBusy = false }
        do {
            try await deleter(item)
            return true
        } catch {
            showToast(L10n.t("删除失败：{error}", ["error": describeError(error)]), isError: true)
            return false
        }
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
    }
}

/// 资料库详情页底部的「相关短片」分页模型（演员 / 工作室 / 标签 / 集合共用）。
@MainActor
@Observable
final class EntityScenesModel {
    static let perPage = 30

    private let api: StashAPI
    private let sceneFilter: [String: JSONValue]

    private(set) var items: [Scene] = []
    private(set) var total = 0
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var hasMore = true
    private(set) var errorMessage = ""
    private var page = 0

    init(api: StashAPI, sceneFilter: [String: JSONValue]) {
        self.api = api
        self.sceneFilter = sceneFilter
    }

    func start() async {
        guard items.isEmpty, !isLoading else { return }
        await loadMore()
    }

    func loadMore() async {
        guard !isLoadingMore, !isLoading, hasMore else { return }
        isLoading = page == 0
        isLoadingMore = page > 0
        defer {
            isLoading = false
            isLoadingMore = false
        }
        let next = page + 1
        do {
            let result = try await api.findScenes(
                page: next,
                perPage: Self.perPage,
                sort: "date",
                direction: "DESC",
                sceneFilter: sceneFilter
            )
            items.append(contentsOf: result.items)
            total = result.count
            page = next
            hasMore = items.count < total
            errorMessage = ""
        } catch {
            errorMessage = describeError(error)
        }
    }

    func prefetchIfNeeded(current: Scene) {
        guard let index = items.firstIndex(where: { $0.id == current.id }) else { return }
        guard index >= items.count - 4 else { return }
        Task { [weak self] in await self?.loadMore() }
    }
}
