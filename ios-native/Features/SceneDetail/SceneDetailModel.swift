import Foundation
import Observation

/// 短片详情状态：加载、收藏、已看计数、默认文件。
@MainActor
@Observable
final class SceneDetailModel {
    let sceneID: String
    private let api: StashAPI
    private let search: SceneSearch

    private(set) var scene: Scene?
    private(set) var isLoading = true
    private(set) var errorMessage = ""
    private(set) var isBusy = false
    /// 只有本次会话里设过默认文件才知道 id（Stash 的 Scene 不直接暴露 primary 标记）。
    private(set) var primaryFileID = ""

    var toastMessage: String?
    var toastIsError = false

    init(sceneID: String, api: StashAPI, search: SceneSearch) {
        self.sceneID = sceneID
        self.api = api
        self.search = search
    }

    func load() async {
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }
        do {
            let fetched = try await api.scene(id: sceneID)
            scene = fetched
            if fetched == nil { errorMessage = "加载失败" }
        } catch {
            errorMessage = SceneListModel.message(for: error)
        }
    }

    func toggleFavorite() async {
        guard let current = scene, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let target = !current.organized
        do {
            try await api.updateScene(id: current.id, fields: ["organized": .bool(target)])
            scene = current.applying(organized: target)
            await search.invalidate()
        } catch {
            showToast(SceneListModel.message(for: error), isError: true)
        }
    }

    func markPlayed() async {
        guard let current = scene, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let count = try await api.addPlay(sceneID: current.id)
            scene = current.applying(playCount: count)
            showToast(L10n.t("已标记已看（{count} 次）", ["count": count]))
            await search.invalidate()
        } catch {
            showToast(L10n.t("标记已看失败：{error}", ["error": SceneListModel.message(for: error)]), isError: true)
        }
    }

    func resetPlays() async {
        guard let current = scene, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await api.resetPlays(sceneID: current.id)
            scene = current.applying(playCount: 0)
            showToast("已重置已看")
            await search.invalidate()
        } catch {
            showToast(L10n.t("重置失败：{error}", ["error": SceneListModel.message(for: error)]), isError: true)
        }
    }

    /// 设置默认文件（Stash 0.31+ `SceneUpdateInput.primary_file_id`）。
    func setPrimaryFile(_ fileID: String) async {
        guard let current = scene, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await api.updateScene(id: current.id, fields: ["primary_file_id": .string(fileID)])
            primaryFileID = fileID
            showToast("已设为默认文件")
        } catch {
            showToast(L10n.t("设置失败：{error}", ["error": SceneListModel.message(for: error)]), isError: true)
        }
    }

    /// 为当前短片补生成封面（服务端后台任务，只补缺失，不覆盖已有封面）。
    func generateCover() async {
        guard let current = scene, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            try await api.generateCovers(sceneIDs: [current.id])
            showToast("已提交生成封面任务，可到「Stash 任务」查看进度")
        } catch {
            showToast(L10n.t("生成封面失败：{error}", ["error": SceneListModel.message(for: error)]), isError: true)
        }
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
    }
}
