import SwiftUI

/// 短片列表的所有导航目标（详情 → 编辑仍在同一个栈里，便于返回保持位置）。
/// 栈用 `NavigationPath`：详情里的演员 / 工作室 / 标签走资料库路由，两种值共存一条栈。
enum SceneRoute: Hashable {
    case detail(String)
    case edit(String)
}

/// 短片列表：双排卡片 + 搜索 + 排序 + 筛选 + 无限滚动 + 多选批量。
///
/// 交互按 iOS 习惯重做（系统搜索栏、菜单、底部批量条），
/// 数据与写回语义与 Flutter 的 `scene_list_page` 对齐。
struct SceneListView: View {
    let mode: SceneListModel.Mode

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @State private var model: SceneListModel?
    @State private var path = NavigationPath()
    @State private var showFilter = false
    @State private var showTasks = false
    @State private var batchSheet: BatchSheet?
    @State private var showRatingDialog = false
    @State private var options = FilterOptions()
    @State private var groups: [SceneGroup] = []
    @State private var isLoadingOptions = false

    private enum BatchSheet: String, Identifiable {
        case tags, studios, performers, groups

        var id: String { rawValue }
    }

    /// 回到顶部用的静态锚点 id（刻意不用首张卡片的 id：懒加载下它可能还没实例化）。
    private static let topAnchorID = "scene-list-top"

    var body: some View {
        Group {
            if let model {
                content(model: model)
            } else {
                ProgressView()
            }
        }
        .task {
            if model == nil {
                let created = SceneListModel(
                    mode: mode,
                    api: session.api,
                    search: session.search,
                    filterOptions: session.filterOptions,
                    batch: session.batch,
                    metrics: .shared
                )
                model = created
                await created.start()
            }
        }
    }

    @ViewBuilder
    private func content(model: SceneListModel) -> some View {
        @Bindable var model = model

        NavigationStack(path: $path) {
            GeometryReader { proxy in
                let columns = AdaptiveGrid.columns(AdaptiveGrid.columnCount(for: proxy.size.width))
                // 刻意不用 `.scrollPosition(id:)` 跟踪位置：拖动 / 回弹期间它每帧回写 @State，
                // 会让整页（含 NavigationStack、toolbar、全部卡片）跟着重算，表现为下拉手势发涩。
                // 只有「排序 / 筛选 / 搜索」重载才会显式回到顶部。
                ScrollViewReader { scroller in
                    ScrollView {
                        // 静态锚点：回到顶部不依赖第一张卡片是否已实例化。
                        Color.clear
                            .frame(height: 0)
                            .id(Self.topAnchorID)

                        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                            ForEach(model.items) { scene in
                                card(for: scene, model: model)
                                    .onAppear { model.prefetchIfNeeded(current: scene) }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 6)
                        .padding(.bottom, 16)

                        if model.isLoadingMore {
                            ProgressView()
                                .padding(.vertical, 18)
                        }
                    }
                    // 下拉刷新只替换首屏：不清空 items、不动 reloadToken，卡片复用不重建。
                    .refreshable { await model.pullToRefresh() }
                    .onChange(of: model.reloadToken) { _, _ in
                        // 排序 / 筛选 / 搜索变化后回到顶部；静默刷新与下拉刷新不动 reloadToken，位置保持。
                        scroller.scrollTo(Self.topAnchorID, anchor: .top)
                    }
                }
                .overlay {
                    if model.items.isEmpty, !model.isLoadingMore {
                        StatusView(
                            isLoading: model.isLoading,
                            message: model.errorMessage.isEmpty ? "没有短片" : model.errorMessage,
                            onRetry: { Task { await model.reload() } }
                        )
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(model.title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $model.query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "搜索标题 / 演员 / 标签"
            )
            .onSubmit(of: .search) {
                Task { await model.submitSearch() }
            }
            .onChange(of: model.query) { oldValue, newValue in
                if newValue.isEmpty, !oldValue.isEmpty {
                    Task { await model.clearSearch() }
                }
            }
            .onChange(of: path) { _, newPath in
                if newPath.isEmpty {
                    Task { await model.refreshIfNeeded() }
                }
            }
            .onChange(of: session.batch.completedCount) { _, _ in
                Task { await model.handleBatchCompletion() }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    BatchTaskButton(center: session.batch) { showTasks = true }
                    Menu {
                        Picker("排序", selection: Binding(
                            get: { model.sort },
                            set: { key in Task { await model.setSort(key) } }
                        )) {
                            ForEach(SceneSortOption.all) { option in
                                Text(option.label).tag(option.key)
                            }
                        }
                        Divider()
                        Button {
                            Task { await model.toggleDirection() }
                        } label: {
                            Text(model.direction == "DESC" ? "方向：从新到旧" : "方向：从旧到新")
                        }
                    } label: {
                        Label(model.sortLabel, systemImage: "arrow.up.arrow.down")
                    }
                    Button {
                        showFilter = true
                    } label: {
                        Label(model.filterSummary, systemImage: "line.3.horizontal.decrease.circle")
                    }
                    Button {
                        model.toggleSelectionMode()
                    } label: {
                        Text(model.isSelecting ? "取消" : "多选")
                    }
                    .disabled(model.items.isEmpty)
                }
            }
            .navigationDestination(for: SceneRoute.self) { route in
                switch route {
                case .detail(let id):
                    SceneDetailView(
                        sceneID: id,
                        onChanged: { model.markDirty() },
                        openPerformer: openPerformer,
                        openStudio: openStudio,
                        openTag: openTag
                    )
                case .edit(let id):
                    SceneEditView(sceneID: id) {
                        model.markDirty()
                    }
                }
            }
            // 短片详情里的演员 / 工作室 / 标签，以及这些详情页内部的编辑 / 合并 / 上下级，
            // 与资料库页共用同一套强类型映射；详情页写回后标记短片列表待刷新。
            .navigationDestination(for: LibraryRoute.self) { route in
                LibraryRouteView(
                    route: route,
                    openScene: { path.append(SceneRoute.detail($0)) },
                    openTag: openTag,
                    openPerformer: openPerformer,
                    openStudio: openStudio,
                    onDetailChanged: { _ in model.markDirty() },
                    onEditSaved: { _ in model.markDirty() }
                )
            }
            .sheet(isPresented: $showFilter) {
                SceneFilterView(initial: model.filter) { newFilter in
                    Task { await model.apply(newFilter) }
                }
            }
            .sheet(isPresented: $showTasks) {
                BatchTasksView(center: session.batch)
            }
            .sheet(item: $batchSheet) { sheet in
                batchSheetContent(sheet, model: model)
            }
            .confirmationDialog("设置评分", isPresented: $showRatingDialog) {
                ForEach([20, 40, 60, 80, 100], id: \.self) { value in
                    Button("★ \(value / 20)") { model.batchRating(value) }
                }
                Button("清除评分", role: .destructive) { model.batchRating(0) }
                Button("取消", role: .cancel) {}
            }
            .safeAreaInset(edge: .bottom) {
                if model.isSelecting {
                    batchBar(model: model)
                }
            }
            .toast($model.toastMessage, isError: model.toastIsError)
        }
    }

    @ViewBuilder
    private func card(
        for scene: Scene,
        model: SceneListModel
    ) -> some View {
        SceneCardView(
            scene: scene,
            isSelecting: model.isSelecting,
            isSelected: model.selected.contains(scene.id)
        ) {
            if model.isSelecting {
                model.toggleSelection(scene.id)
            } else {
                path.append(SceneRoute.detail(scene.id))
            }
        }
    }

    // MARK: - 路由

    /// 详情里的实体跳转与资料库页共用 `LibraryRoute`，这里只管往本栈推。
    private func openPerformer(_ id: String) {
        path.append(LibraryRoute.performer(id))
    }

    private func openStudio(_ id: String) {
        path.append(LibraryRoute.studio(id))
    }

    private func openTag(_ id: String) {
        path.append(LibraryRoute.tag(id))
    }

    // MARK: - 批量条

    private func batchBar(model: SceneListModel) -> some View {
        VStack(spacing: 0) {
            Divider()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text(model.selected.isEmpty
                         ? L10n.t("请先勾选短片", settings.language)
                         : L10n.t("已选 {count}", settings.language, ["count": model.selected.count]))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 4)

                    Button("全选") { model.toggleSelectAll() }
                        .disabled(model.items.isEmpty)
                    Group {
                        Button("已看") { model.batchMarkPlayed() }
                        Button("标签") { openBatchSheet(.tags, model: model) }
                        Button("集合") { openBatchSheet(.groups, model: model) }
                        Button("工作室") { openBatchSheet(.studios, model: model) }
                        Button("演员") { openBatchSheet(.performers, model: model) }
                        Button {
                            model.batchFavorite(!model.allSelectedOrganized)
                        } label: {
                            Text(model.allSelectedOrganized ? "取消收藏" : "收藏")
                        }
                        Button("评分") { showRatingDialog = true }
                        Button("封面") { model.batchGenerateCovers() }
                    }
                    .disabled(model.selected.isEmpty)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .background(.bar)
    }

    // MARK: - 批量选择器

    private func openBatchSheet(_ sheet: BatchSheet, model: SceneListModel) {
        guard !isLoadingOptions else { return }
        Task {
            isLoadingOptions = true
            defer { isLoadingOptions = false }
            switch sheet {
            case .groups:
                groups = await model.loadGroups()
            default:
                if let loaded = await model.loadFilterOptions() {
                    options = loaded
                } else {
                    return
                }
            }
            batchSheet = sheet
        }
    }

    @ViewBuilder
    private func batchSheetContent(_ sheet: BatchSheet, model: SceneListModel) -> some View {
        switch sheet {
        case .tags:
            MultiSelectSheet(
                title: "选择要添加的标签",
                options: options.tags.map { SelectOption(id: $0.id, name: $0.name) },
                selected: []
            ) { picks in
                model.batchTags(Array(picks), add: true)
            }
        case .studios:
            SingleSelectSheet(
                title: "选择工作室",
                options: options.studios.map { SelectOption(id: $0.id, name: $0.name) }
            ) { id in
                model.batchStudio(id)
            }
        case .performers:
            MultiSelectSheet(
                title: "选择要添加的演员",
                options: options.performers.map { SelectOption(id: $0.id, name: $0.name) },
                selected: []
            ) { picks in
                model.batchPerformers(Array(picks))
            }
        case .groups:
            MultiSelectSheet(
                title: "选择要加入的集合",
                options: groups.map { SelectOption(id: $0.id, name: $0.name) },
                selected: []
            ) { picks in
                model.batchGroups(Array(picks))
            }
        }
    }
}
