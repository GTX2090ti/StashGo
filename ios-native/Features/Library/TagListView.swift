import SwiftUI

/// 标签列表：按名称分页 + 搜索。行式列表，点击进标签详情（相关短片）。
struct TagListView: View {
    @Bindable var model: EntityListModel<Tag>

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(model.items) { tag in
                    VStack(spacing: 0) {
                        NavigationLink(value: LibraryRoute.tag(tag.id)) {
                            row(tag)
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                    .id(tag.id)
                    .onAppear { model.prefetchIfNeeded(current: tag) }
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
        .searchable(text: $model.query, prompt: "搜索标签")
        .onSubmit(of: .search) { Task { await model.submitSearch() } }
        .onChange(of: model.query) { _, newValue in
            if newValue.isEmpty { Task { await model.reload() } }
        }
        .refreshable { await model.reload() }
        .overlay {
            if model.items.isEmpty, !model.isLoading {
                StatusView(
                    message: model.errorMessage.isEmpty ? "没有标签" : model.errorMessage,
                    onRetry: { Task { await model.reload() } }
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model.reload() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("刷新")
            }
        }
        .onAppear { Task { await model.refreshIfNeeded() } }
        .task { await model.start() }
    }

    private func row(_ tag: Tag) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "tag")
                .foregroundStyle(.tint)
                .frame(width: 22)
            Text(tag.name)
                .font(.subheadline)
                .lineLimit(1)
            Spacer(minLength: 6)
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }
}
