import SwiftUI

/// 演员合并：搜索源演员（可多选）→ 并入目标演员（performerMerge）。
///
/// 用于处理同名 / 重复演员：源演员的短片、标签、别名归并到目标，源条目删除。
/// 目标演员本身不可勾选（Flutter 同样置灰）。
struct PerformerMergeView: View {
    let targetID: String
    let targetName: String
    var onChanged: () -> Void = {}

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var results: [Performer] = []
    @State private var selected: Set<String> = []
    @State private var isLoading = false
    @State private var isMerging = false
    @State private var errorMessage = ""

    var body: some View {
        List {
            if !errorMessage.isEmpty {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section {
                if results.isEmpty, !isLoading {
                    Text("没有匹配的演员")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(results) { performer in
                    row(performer)
                }
            } footer: {
                Text(
                    L10n.t(
                        "选择要并入「{name}」的源演员（可多选）。",
                        settings.language,
                        ["name": targetName.isEmpty ? L10n.t("当前演员", settings.language) : targetName]
                    )
                    + L10n.t("合并后相关短片、标签、别名等归并到目标演员，源演员条目删除。", settings.language)
                )
                    .font(.footnote)
            }
        }
        .searchable(text: $query, prompt: "搜索演员")
        .onSubmit(of: .search) { Task { await search() } }
        .task {
            if results.isEmpty { await search() }
        }
        .navigationTitle("合并演员")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await merge() }
                } label: {
                    Text(isMerging ? "合并中…" : "合并")
                }
                .disabled(selected.isEmpty || isMerging)
            }
        }
        .overlay {
            if isLoading {
                ProgressView()
            }
        }
    }

    private func row(_ performer: Performer) -> some View {
        let isTarget = performer.id == targetID
        let isSelected = selected.contains(performer.id)
        return Button {
            guard !isTarget else { return }
            if isSelected {
                selected.remove(performer.id)
            } else {
                selected.insert(performer.id)
            }
        } label: {
            HStack(spacing: 10) {
                RemoteImage(rawPath: performer.imagePath, contentMode: .fill)
                    .frame(width: 58, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(performer.name)
                            .font(.subheadline)
                            .lineLimit(1)
                        if isTarget {
                            Text("目标")
                                .font(.caption2)
                                .foregroundStyle(.tint)
                        }
                    }
                    if !performer.birthdate.isEmpty {
                        Text(performer.birthdate)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
            .contentShape(Rectangle())
            .opacity(isTarget ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .disabled(isTarget)
    }

    private func search() async {
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }
        do {
            let result = try await session.api.findPerformers(
                page: 1,
                perPage: 100,
                q: query,
                sort: "name",
                direction: "ASC"
            )
            results = result.items
            let known = Set(result.items.map(\.id))
            selected = selected.filter { known.contains($0) }
        } catch {
            errorMessage = L10n.t("搜索失败：{error}", settings.language, ["error": describeError(error)])
        }
    }

    private func merge() async {
        guard !selected.isEmpty else { return }
        isMerging = true
        errorMessage = ""
        defer { isMerging = false }
        do {
            try await session.api.mergePerformers(
                sources: Array(selected),
                destination: targetID
            )
            onChanged()
            dismiss()
        } catch {
            errorMessage = L10n.t("合并失败：{error}", settings.language, ["error": describeError(error)])
        }
    }
}
