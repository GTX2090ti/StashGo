import Foundation
import Observation

/// 批量识别页状态：范围（全部 / 指定文件夹）+ 来源多选（顺序即优先级）+ 选项。
///
/// 与 Flutter 的 `identify_page.dart` 对齐：来源按「刮削器 → Stash-box」的列表
/// 顺序组装，不按点击顺序；没选来源或选了「指定文件夹」却没勾目录时只提示、不提交。
@MainActor
@Observable
final class IdentifyModel {
    private(set) var isLoading = true
    private(set) var errorMessage = ""
    private(set) var isLoaded = false

    private(set) var scrapers: [Scraper] = []
    private(set) var stashBoxes: [StashBox] = []
    private(set) var libraryPaths: [String] = []

    /// true = 全部短片；false = 仅勾选的文件夹。
    var scopeAll = true
    private(set) var scopePaths: Set<String> = []

    private(set) var selectedScraperIDs: Set<String> = []
    private(set) var selectedBoxEndpoints: Set<String> = []

    var options = IdentifyOptions()
    private(set) var isSubmitting = false

    var toastMessage: String?
    var toastIsError = false

    private let api: StashAPI

    init(api: StashAPI) {
        self.api = api
    }

    // MARK: - 派生

    /// 与 Flutter 的 `_hasSource` 一致：勾选集合非空即算已选来源。
    /// 注意它与 `sources` 语义不同——后者按已加载列表过滤（同 Flutter `_buildSources`），
    /// 未加载的 id 不会出现在请求里，但仍算「已勾选」。
    var hasSource: Bool {
        !selectedScraperIDs.isEmpty || !selectedBoxEndpoints.isEmpty
    }

    var hasAnySource: Bool {
        !scrapers.isEmpty || !stashBoxes.isEmpty
    }

    /// 勾选顺序即优先级：按列表顺序（刮削器在前、Stash-box 在后）组装。
    var sources: [IdentifySource] {
        var list: [IdentifySource] = []
        for scraper in scrapers where selectedScraperIDs.contains(scraper.id) {
            list.append(.scraper(id: scraper.id))
        }
        for box in stashBoxes where selectedBoxEndpoints.contains(box.endpoint) {
            list.append(.stashBox(endpoint: box.endpoint))
        }
        return list
    }

    // MARK: - 加载

    func load() async {
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        async let scrapers = self.api.scrapers(kind: .scene)
        async let boxes = self.api.stashBoxes()
        async let paths = self.api.libraryPaths()

        do {
            let (fetchedScrapers, fetchedBoxes, fetchedPaths) = try await (scrapers, boxes, paths)
            self.scrapers = fetchedScrapers
            self.stashBoxes = fetchedBoxes
            libraryPaths = fetchedPaths
            scopePaths = scopePaths.intersection(Set(fetchedPaths))
            isLoaded = true
        } catch {
            errorMessage = L10n.t("加载失败：{error}", ["error": Self.message(for: error)])
        }
    }

    // MARK: - 选择

    func toggleScraper(_ id: String) {
        if selectedScraperIDs.contains(id) {
            selectedScraperIDs.remove(id)
        } else {
            selectedScraperIDs.insert(id)
        }
    }

    func toggleBox(_ endpoint: String) {
        if selectedBoxEndpoints.contains(endpoint) {
            selectedBoxEndpoints.remove(endpoint)
        } else {
            selectedBoxEndpoints.insert(endpoint)
        }
    }

    func selectAllSources() {
        selectedScraperIDs = Set(scrapers.map(\.id))
        selectedBoxEndpoints = Set(stashBoxes.map(\.endpoint))
    }

    func clearSources() {
        selectedScraperIDs = []
        selectedBoxEndpoints = []
    }

    func applyPaths(_ paths: Set<String>) {
        scopePaths = paths
    }

    // MARK: - 提交

    func submit() async {
        guard !isSubmitting else { return }
        guard hasSource else {
            showToast(L10n.t("请至少选择一个识别来源"), isError: true)
            return
        }
        if !scopeAll, scopePaths.isEmpty {
            showToast(L10n.t("请选择至少一个文件夹，或改为识别全部"), isError: true)
            return
        }

        isSubmitting = true
        defer { isSubmitting = false }
        do {
            try await api.identifyScenes(
                sources: sources,
                options: options,
                paths: scopeAll ? nil : scopePaths.sorted()
            )
            showToast(
                scopeAll
                    ? L10n.t("批量识别已提交，全部短片将按所选来源匹配")
                    : L10n.t("批量识别已提交，共 {count} 个文件夹", ["count": scopePaths.count])
            )
        } catch {
            showToast(
                L10n.t("识别失败：{error}", ["error": Self.message(for: error)]),
                isError: true
            )
        }
    }

    // MARK: - 辅助

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
    }

    static func message(for error: Error) -> String {
        (error as? StashError)?.errorDescription ?? error.localizedDescription
    }

    /// 路径短名：取最后两段（`/data/PT/SET/CSPL` → `…/SET/CSPL`）。
    nonisolated static func shortPath(_ path: String) -> String {
        let parts = path
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/")
            .map(String.init)
        guard parts.count > 2 else { return path }
        return "…/" + parts.suffix(2).joined(separator: "/")
    }
}
