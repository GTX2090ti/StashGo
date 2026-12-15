import SwiftUI

/// 工作室列表：图标网格（至少 3 列）+ 搜索 + 排序 + 手动添加。
struct StudioListView: View {
    @Bindable var model: EntityListModel<Studio>
    var onCreate: () -> Void = {}

    @Environment(SettingsStore.self) private var settings

    var body: some View {
        GeometryReader { proxy in
            let columns = AdaptiveGrid.columns(
                max(3, AdaptiveGrid.columnCount(for: proxy.size.width))
            )
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                    ForEach(model.items) { studio in
                        NavigationLink(value: LibraryRoute.studio(studio.id)) {
                            card(studio)
                        }
                        .buttonStyle(.plain)
                        .onAppear { model.prefetchIfNeeded(current: studio) }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 12)
                .padding(.top, 8)

                ListFooter(
                    isLoading: model.isLoadingMore,
                    errorMessage: model.errorMessage,
                    isEmpty: model.items.isEmpty
                ) {
                    Task { await model.loadMore() }
                }
            }
            .scrollPosition(id: $model.topID, anchor: .top)
        }
        .searchable(text: $model.query, prompt: "搜索工作室")
        .onSubmit(of: .search) { Task { await model.submitSearch() } }
        .onChange(of: model.query) { _, newValue in
            if newValue.isEmpty { Task { await model.reload() } }
        }
        .refreshable { await model.reload() }
        .overlay {
            if model.items.isEmpty, !model.isLoading {
                StatusView(
                    message: model.errorMessage.isEmpty ? "没有工作室" : model.errorMessage,
                    onRetry: { Task { await model.reload() } }
                )
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Picker("排序", selection: Binding(
                        get: { model.sort },
                        set: { key in Task { await model.setSort(key) } }
                    )) {
                        ForEach(model.sortOptions) { option in
                            Text(option.label).tag(option.key)
                        }
                    }
                    Divider()
                    Button {
                        Task { await model.toggleDirection() }
                    } label: {
                        Text(L10n.t("方向：{direction}", settings.language, ["direction": model.directionLabel]))
                    }
                } label: {
                    Label(model.sortLabel, systemImage: "arrow.up.arrow.down")
                }
                Button(action: onCreate) {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加工作室")
            }
        }
        .onAppear { Task { await model.refreshIfNeeded() } }
        .task { await model.start() }
    }

    private func card(_ studio: Studio) -> some View {
        VStack(spacing: 5) {
            RemoteImage(rawPath: studio.imagePath, contentMode: .fill)
                .aspectRatio(1, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(studio.name)
                .font(.footnote)
                .lineLimit(1)
                .multilineTextAlignment(.center)
            Text(L10n.t("{count} 个短片", settings.language, ["count": studio.sceneCount]))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
