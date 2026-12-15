import SwiftUI

/// 集合列表：行式列表（封面 + 名称 + 日期 / 工作室 / 短片数）+ 搜索 + 排序 + 添加。
struct GroupListView: View {
    @Bindable var model: EntityListModel<SceneGroup>
    var onCreate: () -> Void = {}

    @Environment(SettingsStore.self) private var settings

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(model.items) { group in
                    VStack(spacing: 0) {
                        NavigationLink(value: LibraryRoute.group(group.id)) {
                            row(group)
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                    .id(group.id)
                    .onAppear { model.prefetchIfNeeded(current: group) }
                }
                ListFooter(
                    isLoading: model.isLoadingMore,
                    errorMessage: model.errorMessage,
                    isEmpty: model.items.isEmpty
                ) {
                    Task { await model.loadMore() }
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 14)
        }
        .scrollPosition(id: $model.topID, anchor: .top)
        .searchable(text: $model.query, prompt: "搜索集合")
        .onSubmit(of: .search) { Task { await model.submitSearch() } }
        .onChange(of: model.query) { _, newValue in
            if newValue.isEmpty { Task { await model.reload() } }
        }
        .refreshable { await model.reload() }
        .overlay {
            if model.items.isEmpty, !model.isLoading {
                StatusView(
                    message: model.errorMessage.isEmpty ? "没有集合" : model.errorMessage,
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
                .accessibilityLabel("添加集合")
            }
        }
        .onAppear { Task { await model.refreshIfNeeded() } }
        .task { await model.start() }
    }

    private func row(_ group: SceneGroup) -> some View {
        HStack(spacing: 10) {
            RemoteImage(rawPath: group.frontImagePath, contentMode: .fill)
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(group.name)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(meta(for: group))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    /// 日期 · 工作室 · 短片数（与 Flutter 的拼接顺序一致）。
    private func meta(for group: SceneGroup) -> String {
        var parts: [String] = []
        if !group.date.isEmpty { parts.append(group.date) }
        if let studio = group.studio, !studio.name.isEmpty { parts.append(studio.name) }
        parts.append(L10n.t("{count} 个短片", settings.language, ["count": group.sceneCount]))
        return parts.joined(separator: " · ")
    }
}
