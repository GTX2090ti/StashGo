import Foundation
import Observation

/// 短片编辑状态：加载原值 + 选项 + 集合成员关系，保存时只提交差异字段。
@MainActor
@Observable
final class SceneEditModel {
    let sceneID: String
    private let api: StashAPI
    private let filterOptions: FilterOptionsCache
    private let search: SceneSearch

    private(set) var scene: Scene?
    private(set) var draft: SceneEditDraft?
    private(set) var options = FilterOptions()
    private(set) var groups: [Group] = []
    private(set) var isLoading = true
    private(set) var isSaving = false
    private(set) var errorMessage = ""
    /// 集合成员关系是否读到；没读到就不提交 groups（否则会覆盖掉已有成员）。
    private(set) var groupsLoaded = false

    var toastMessage: String?
    var toastIsError = false

    init(sceneID: String, api: StashAPI, filterOptions: FilterOptionsCache, search: SceneSearch) {
        self.sceneID = sceneID
        self.api = api
        self.filterOptions = filterOptions
        self.search = search
    }

    var changedFieldCount: Int { draft?.diff().count ?? 0 }

    // MARK: - 加载

    func load() async {
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        do {
            guard let loaded = try await api.scene(id: sceneID) else {
                errorMessage = "加载失败"
                return
            }
            scene = loaded

            // 选项与集合加载失败不影响改标题这类基础字段：失败就留空，
            // 但集合失败必须让 groupsLoaded 保持 false，否则保存会把已有成员清掉。
            do {
                options = try await filterOptions.load(api)
            } catch {
                options = FilterOptions()
            }
            do {
                groups = try await api.findGroups().items
            } catch {
                groups = []
            }

            var groupIDs: Set<String> = []
            var groupIndex: [String: Int] = [:]
            do {
                let links = try await api.sceneGroups(sceneIDs: [sceneID])
                if let list = links[sceneID] {
                    groupsLoaded = true
                    for link in list {
                        groupIDs.insert(link.groupID)
                        if let index = link.sceneIndex {
                            groupIndex[link.groupID] = index
                        }
                    }
                }
            } catch {
                groupsLoaded = false
            }

            draft = SceneEditDraft(
                scene: loaded,
                groupIDs: groupIDs,
                groupIndex: groupIndex,
                groupsLoaded: groupsLoaded
            )
        } catch {
            errorMessage = L10n.t("加载失败：{error}", ["error": SceneListModel.message(for: error)])
        }
    }

    // MARK: - 保存

    /// 返回 true 表示有写回（或本来就无改动，可直接关闭）。
    func save() async -> Bool {
        guard let draft else { return false }
        let fields = draft.diff()
        guard !fields.isEmpty else { return true }

        isSaving = true
        errorMessage = ""
        defer { isSaving = false }
        do {
            try await api.updateScene(id: sceneID, fields: fields)
            await search.invalidate()
            return true
        } catch {
            errorMessage = L10n.t("保存失败：{error}", ["error": SceneListModel.message(for: error)])
            return false
        }
    }

    // MARK: - 新建实体

    /// 新建工作室：先查同名（0.31.1 不允许重名）→ 存在则直接选中，否则创建。
    func createStudio(named name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let existing = await api.findStudiosByName(trimmed)
            if let found = existing.first {
                selectStudio(id: found.id, name: found.name)
                showToast(L10n.t("工作室已存在，已选中：{name}", ["name": found.name]))
                return
            }
            let id = try await api.createStudio(name: trimmed)
            selectStudio(id: id, name: trimmed)
            await filterOptions.invalidate()
            await search.invalidate()
        } catch {
            showToast(L10n.t("创建失败：{error}", ["error": SceneListModel.message(for: error)]), isError: true)
        }
    }

    /// 新建标签：先查同名，存在则选中，否则创建。
    func createTag(named name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let existing = await api.findTagsByName(trimmed)
            if let found = existing.first {
                selectTag(id: found.id, name: found.name)
                showToast(L10n.t("标签已存在，已选中：{name}", ["name": found.name]))
                return
            }
            let id = try await api.createTag(name: trimmed)
            selectTag(id: id, name: trimmed)
            await filterOptions.invalidate()
            await search.invalidate()
        } catch {
            showToast(L10n.t("创建失败：{error}", ["error": SceneListModel.message(for: error)]), isError: true)
        }
    }

    /// 新建集合并直接勾选；成员关系仍由保存短片时写入。
    func createGroup(named name: String) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            let created = try await api.createGroup(name: trimmed)
            if !groups.contains(where: { $0.id == created.id }) {
                groups.append(created)
                groups.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            }
            draft?.groupIDs.insert(created.id)
            await search.invalidate()
        } catch {
            showToast(L10n.t("创建失败：{error}", ["error": SceneListModel.message(for: error)]), isError: true)
        }
    }

    private func selectStudio(id: String, name: String) {
        if !options.studios.contains(where: { $0.id == id }) {
            options.studios.append(Studio(id: id, name: name))
        }
        draft?.studioID = id
    }

    private func selectTag(id: String, name: String) {
        if !options.tags.contains(where: { $0.id == id }) {
            options.tags.append(Tag(id: id, name: name))
        }
        draft?.tagIDs.insert(id)
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
    }
}
