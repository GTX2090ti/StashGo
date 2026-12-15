import SwiftUI

/// 资料库四个子页（标签 / 演员 / 工作室 / 集合），与 Flutter 的 `LibraryPage` 对齐。
///
/// iOS 用分段控件代替顶部 TabBar：子页模型由本视图持有，切页签不重新拉数据；
/// 单个 `NavigationStack` 负责详情 / 表单 / 合并页的跳转。
struct LibraryView: View {
    @Environment(AppSession.self) private var session

    @State private var tab: LibraryTab = .tags
    @State private var path: [LibraryRoute] = []
    @State private var tagModel: EntityListModel<Tag>?
    @State private var performerModel: EntityListModel<Performer>?
    @State private var studioModel: EntityListModel<Studio>?
    @State private var groupModel: EntityListModel<SceneGroup>?

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("资料库", selection: $tab) {
                    ForEach(LibraryTab.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .padding(.bottom, 2)

                tabContent
            }
            .navigationTitle("资料库")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: LibraryRoute.self) { route in
                destination(route)
            }
            .task { await prepareModels() }
        }
    }

    // MARK: - 子页

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .tags:
            if let tagModel {
                TagListView(model: tagModel)
            } else {
                ProgressView()
            }
        case .performers:
            if let performerModel {
                PerformerListView(model: performerModel) {
                    path.append(.performerCreate)
                }
            } else {
                ProgressView()
            }
        case .studios:
            if let studioModel {
                StudioListView(model: studioModel) {
                    path.append(.studioCreate)
                }
            } else {
                ProgressView()
            }
        case .groups:
            if let groupModel {
                GroupListView(model: groupModel) {
                    path.append(.groupCreate)
                }
            } else {
                ProgressView()
            }
        }
    }

    // MARK: - 路由

    @ViewBuilder
    private func destination(_ route: LibraryRoute) -> some View {
        switch route {
        case .scene(let id):
            SceneDetailView(sceneID: id)
        case .tag(let id):
            TagDetailView(tagID: id, openScene: openScene)
        case .performer(let id):
            PerformerDetailView(
                performerID: id,
                onChanged: {
                    markDirty(.performers)
                    invalidateCaches()
                },
                openScene: openScene,
                openTag: openTag
            )
        case .performerCreate:
            PerformerEditView(performerID: nil) {
                markDirty(.performers)
            }
        case .performerEdit(let id):
            PerformerEditView(performerID: id) {
                markDirty(.performers)
            }
        case .performerMerge(let id, let name):
            PerformerMergeView(targetID: id, targetName: name) {
                markDirty(.performers)
            }
        case .studio(let id):
            StudioDetailView(
                studioID: id,
                onChanged: {
                    markDirty(.studios)
                    invalidateCaches()
                },
                openScene: openScene
            )
        case .studioCreate:
            StudioEditView(studioID: nil) {
                markDirty(.studios)
            }
        case .studioEdit(let id):
            StudioEditView(studioID: id) {
                markDirty(.studios)
            }
        case .group(let id):
            GroupDetailView(
                groupID: id,
                openScene: openScene,
                openTag: openTag
            )
        case .groupCreate:
            GroupEditView(group: nil) {
                markDirty(.groups)
            }
        case .groupEdit(let group):
            GroupEditView(group: group) {
                markDirty(.groups)
            }
        }
    }

    // MARK: - 动作

    private func openScene(_ id: String) {
        path.append(.scene(id))
    }

    private func openTag(_ id: String) {
        path.append(.tag(id))
    }

    private func markDirty(_ target: LibraryTab) {
        switch target {
        case .tags: tagModel?.markDirty()
        case .performers: performerModel?.markDirty()
        case .studios: studioModel?.markDirty()
        case .groups: groupModel?.markDirty()
        }
    }

    /// 新建 / 删除实体后，筛选面板与合并搜索的缓存都要失效（Flutter 版同样处理）。
    private func invalidateCaches() {
        Task {
            await session.filterOptions.invalidate()
            await session.search.invalidate()
        }
    }

    // MARK: - 装配

    private func prepareModels() async {
        guard tagModel == nil else { return }
        let api = session.api
        tagModel = EntityListModel<Tag>(
            perPage: 100,
            sortOptions: EntitySortOption.none,
            initialSort: "name"
        ) { page, perPage, q, sort, direction in
            try await api.findTagsPaged(
                page: page,
                perPage: perPage,
                q: q,
                sort: sort,
                direction: direction
            )
        }
        performerModel = EntityListModel<Performer>(
            perPage: 60,
            sortOptions: EntitySortOption.performer,
            initialSort: "name"
        ) { page, perPage, q, sort, direction in
            try await api.findPerformers(
                page: page,
                perPage: perPage,
                q: q,
                sort: sort,
                direction: direction
            )
        }
        studioModel = EntityListModel<Studio>(
            perPage: 60,
            sortOptions: EntitySortOption.studio,
            initialSort: "name"
        ) { page, perPage, q, sort, direction in
            try await api.findStudios(
                page: page,
                perPage: perPage,
                q: q,
                sort: sort,
                direction: direction
            )
        }
        groupModel = EntityListModel<SceneGroup>(
            perPage: 60,
            sortOptions: EntitySortOption.group,
            initialSort: "name"
        ) { page, perPage, q, sort, direction in
            try await api.findGroups(
                page: page,
                perPage: perPage,
                q: q,
                sort: sort,
                direction: direction
            )
        }
    }
}

/// 资料库页签。
enum LibraryTab: String, CaseIterable, Identifiable {
    case tags
    case performers
    case studios
    case groups

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tags: return "标签"
        case .performers: return "演员"
        case .studios: return "工作室"
        case .groups: return "集合"
        }
    }
}

/// 资料库内的导航目标。
enum LibraryRoute: Hashable {
    case scene(String)
    case tag(String)
    case performer(String)
    case studio(String)
    case group(String)
    case performerCreate
    case performerEdit(String)
    case performerMerge(id: String, name: String)
    case studioCreate
    case studioEdit(String)
    case groupCreate
    case groupEdit(SceneGroup)
}
