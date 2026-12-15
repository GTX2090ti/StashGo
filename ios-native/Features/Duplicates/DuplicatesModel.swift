import Foundation
import Observation

/// 去重页状态：按 phash 距离 + 时长差搜索、组内选保留项、合并或删除。
///
/// 与 Flutter 的 `duplicate_page.dart` 对齐：每次合并 / 删除后重新搜索，
/// 分组与保留项索引都重置为默认（每组保留第 1 个）。
@MainActor
@Observable
final class DuplicatesModel {
    static let distanceOptions = [0, 8, 16, 24]
    static let durationOptions: [Double] = [5, 15, 30, 60]

    var distance = 16
    var durationDiff: Double = 15

    private(set) var groups: [[Scene]] = []
    private(set) var isSearching = false
    private(set) var isBusy = false
    private(set) var errorMessage = ""

    /// 组索引 → 保留项在组内的下标；缺省为 0。
    private(set) var keepIndices: [Int: Int] = [:]

    var toastMessage: String?
    var toastIsError = false

    private let api: StashAPI

    init(api: StashAPI) {
        self.api = api
    }

    // MARK: - 搜索

    func search() async {
        guard !isSearching else { return }
        isSearching = true
        errorMessage = ""
        defer { isSearching = false }

        do {
            groups = try await api.findDuplicateScenes(
                distance: distance,
                durationDiff: durationDiff
            )
            keepIndices = [:]
        } catch {
            groups = []
            keepIndices = [:]
            errorMessage = Self.message(for: error)
        }
    }

    // MARK: - 保留项

    func keepIndex(for groupIndex: Int) -> Int {
        keepIndices[groupIndex] ?? 0
    }

    func setKeep(groupIndex: Int, sceneIndex: Int) {
        keepIndices[groupIndex] = sceneIndex
    }

    // MARK: - 合并 / 删除

    /// 把组内除保留项以外的短片并入保留项；返回 true 表示已合并并重新搜索。
    func merge(groupIndex: Int) async -> Bool {
        guard groupIndex >= 0, groupIndex < groups.count else { return false }
        let group = groups[groupIndex]
        guard group.count >= 2 else { return false }
        let keep = keepIndex(for: groupIndex)
        guard keep >= 0, keep < group.count else { return false }

        let destination = group[keep]
        let sources = group.enumerated()
            .filter { $0.offset != keep }
            .map { $0.element.id }
        guard !sources.isEmpty else { return false }

        isBusy = true
        defer { isBusy = false }
        do {
            try await api.mergeScenes(sources: sources, destination: destination.id)
            showToast("合并完成，短片已从库中移除")
            await search()
            return true
        } catch {
            showToast(L10n.t("合并失败：{error}", ["error": Self.message(for: error)]), isError: true)
            return false
        }
    }

    func delete(groupIndex: Int, sceneIndex: Int) async {
        guard groupIndex >= 0, groupIndex < groups.count else { return }
        let group = groups[groupIndex]
        guard sceneIndex >= 0, sceneIndex < group.count else { return }

        isBusy = true
        defer { isBusy = false }
        do {
            try await api.deleteScene(id: group[sceneIndex].id)
            showToast("已删除")
            await search()
        } catch {
            showToast(L10n.t("删除失败：{error}", ["error": Self.message(for: error)]), isError: true)
        }
    }

    /// 合并确认文案里的保留项标题。
    func destinationTitle(groupIndex: Int) -> String {
        guard groupIndex >= 0, groupIndex < groups.count else { return "" }
        let group = groups[groupIndex]
        let keep = keepIndex(for: groupIndex)
        guard keep >= 0, keep < group.count else { return "" }
        let scene = group[keep]
        return scene.title.isEmpty ? scene.id : scene.title
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
    }

    static func message(for error: Error) -> String {
        if let stash = error as? StashError {
            return stash.errorDescription ?? "操作失败"
        }
        return error.localizedDescription
    }
}
