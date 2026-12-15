import SwiftUI

/// 演员列表：头像网格（至少 3 列）+ 搜索 + 排序 + 手动添加。
struct PerformerListView: View {
    @Bindable var model: EntityListModel<Performer>
    var onCreate: () -> Void = {}

    @Environment(SettingsStore.self) private var settings

    var body: some View {
        GeometryReader { proxy in
            let columns = AdaptiveGrid.columns(
                max(3, AdaptiveGrid.columnCount(for: proxy.size.width))
            )
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    ForEach(model.items) { performer in
                        NavigationLink(value: LibraryRoute.performer(performer.id)) {
                            card(performer)
                        }
                        .buttonStyle(.plain)
                        .onAppear { model.prefetchIfNeeded(current: performer) }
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
        .searchable(text: $model.query, prompt: "搜索演员")
        .onSubmit(of: .search) { Task { await model.submitSearch() } }
        .onChange(of: model.query) { _, newValue in
            if newValue.isEmpty { Task { await model.reload() } }
        }
        .refreshable { await model.reload() }
        .overlay {
            if model.items.isEmpty, !model.isLoading {
                StatusView(
                    message: model.errorMessage.isEmpty ? "没有演员" : model.errorMessage,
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
                .accessibilityLabel("添加演员")
            }
        }
        .onAppear { Task { await model.refreshIfNeeded() } }
        .task { await model.start() }
    }

    private func card(_ performer: Performer) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RemoteImage(rawPath: performer.imagePath, contentMode: .fill)
                .aspectRatio(3.0 / 4.0, contentMode: .fit)
                .clipShape(UnevenRoundedRectangle(
                    topLeadingRadius: 12,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 12
                ))

            VStack(alignment: .leading, spacing: 2) {
                Text(performer.name)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                Text(L10n.t("{count} 个场景", settings.language, ["count": performer.sceneCount]))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }
}
