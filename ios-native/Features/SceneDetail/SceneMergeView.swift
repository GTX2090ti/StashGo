import Observation
import SwiftUI

/// 短片合并页：搜索源短片（可多选）→ 合并到目标短片（sceneMerge）。
/// 与 Flutter 的 `merge_page.dart` 对齐：合并后源条目删除，演员 / 标签 / 文件取并集。
struct SceneMergeView: View {
    let targetID: String
    let targetTitle: String
    var onMerged: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var model: SceneMergeModel?
    @State private var query = ""

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .task {
            if model == nil {
                let created = SceneMergeModel(api: session.api, targetID: targetID)
                model = created
                await created.search()
            }
        }
    }

    @ViewBuilder
    private func content(_ model: SceneMergeModel) -> some View {
        @Bindable var model = model

        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("搜索短片标题", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await model.search(query: query) } }
                    Button {
                        Task { await model.search(query: query) }
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if !model.selected.isEmpty {
                    Text(L10n.t(
                        "已选 {count} 个源短片",
                        settings.language,
                        ["count": model.selected.count]
                    ))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                }

                if model.isLoading {
                    StatusView(isLoading: true, message: "")
                } else if model.scenes.isEmpty {
                    StatusView(
                        message: model.errorMessage.isEmpty ? "没有匹配的短片" : model.errorMessage,
                        onRetry: { Task { await model.search(query: query) } }
                    )
                } else {
                    List(model.scenes) { scene in
                        row(scene, model: model)
                    }
                    .listStyle(.plain)
                }

                if !model.errorMessage.isEmpty, !model.scenes.isEmpty {
                    Text(model.errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Color(red: 0.9, green: 0.33, blue: 0.24))
                        .padding(.horizontal, 16)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("合并短片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                footer(model)
            }
        }
    }

    private func row(_ scene: Scene, model: SceneMergeModel) -> some View {
        Button {
            model.toggle(scene.id)
        } label: {
            HStack(spacing: 10) {
                RemoteImage(rawPath: scene.paths.raw, contentMode: .fill)
                    .frame(width: 64, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(scene.displayTitle)
                        .font(.subheadline)
                        .lineLimit(1)
                    if !scene.date.isEmpty {
                        Text(scene.date)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer(minLength: 8)

                Image(systemName: model.selected.contains(scene.id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(model.selected.contains(scene.id) ? Color.accentColor : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func footer(_ model: SceneMergeModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(
                L10n.t(
                    "选择要并入「{name}」的短片（可多选）。",
                    settings.language,
                    ["name": targetTitle.isEmpty ? L10n.t("当前短片", settings.language) : targetTitle]
                )
                + L10n.t("合并后演员/标签/文件取并集，源短片条目删除（视频文件挂到本片），播放与 O 记录一并合并。", settings.language)
            )
            .font(.caption)
            .foregroundStyle(.secondary)

            Button {
                Task {
                    if await model.merge() {
                        onMerged(L10n.t("合并完成，短片已从库中移除", settings.language))
                        dismiss()
                    }
                }
            } label: {
                Text(model.isMerging
                     ? L10n.t("合并中…", settings.language)
                     : L10n.t("合并（{count}）", settings.language, ["count": model.selected.count]))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isMerging || model.selected.isEmpty)
        }
        .padding(16)
        .background(.bar)
    }
}

@MainActor
@Observable
final class SceneMergeModel {
    private let api: StashAPI
    private let targetID: String

    private(set) var scenes: [Scene] = []
    private(set) var isLoading = false
    private(set) var isMerging = false
    private(set) var errorMessage = ""
    private(set) var selected: Set<String> = []

    init(api: StashAPI, targetID: String) {
        self.api = api
        self.targetID = targetID
    }

    func search(query: String = "") async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }

        do {
            let result = try await api.findScenes(
                page: 1,
                perPage: 100,
                q: query.trimmingCharacters(in: .whitespacesAndNewlines),
                sort: "date",
                direction: "DESC"
            )
            scenes = result.items.filter { $0.id != targetID }
            selected = []
        } catch {
            scenes = []
            selected = []
            errorMessage = L10n.t("搜索失败：{error}", ["error": Self.message(for: error)])
        }
    }

    func toggle(_ id: String) {
        if selected.contains(id) {
            selected.remove(id)
        } else {
            selected.insert(id)
        }
    }

    func merge() async -> Bool {
        guard !selected.isEmpty else { return false }
        isMerging = true
        defer { isMerging = false }
        do {
            try await api.mergeScenes(sources: Array(selected), destination: targetID)
            return true
        } catch {
            errorMessage = L10n.t("合并失败：{error}", ["error": Self.message(for: error)])
            return false
        }
    }

    static func message(for error: Error) -> String {
        if let stash = error as? StashError {
            return stash.errorDescription ?? "操作失败"
        }
        return error.localizedDescription
    }
}
