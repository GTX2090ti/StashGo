import SwiftUI

/// 批量识别：范围（全部 / 指定文件夹）+ 来源多选 + 写入选项。
///
/// 入口在设置 → 媒体库工具；提交后由 Stash 后台任务执行，进度到「Stash 任务」看。
struct IdentifyView: View {
    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings

    @State private var model: IdentifyModel?
    @State private var showPathPicker = false

    private var language: AppLanguage { settings.language }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(L10n.t("批量识别", language))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard model == nil else { return }
            let created = IdentifyModel(api: session.api)
            model = created
            await created.load()
        }
    }

    @ViewBuilder
    private func content(_ model: IdentifyModel) -> some View {
        if model.isLoading, !model.isLoaded {
            StatusView(isLoading: true)
        } else if !model.errorMessage.isEmpty, !model.isLoaded {
            StatusView(message: model.errorMessage, onRetry: {
                Task { await model.load() }
            })
        } else {
            form(model)
        }
    }

    private func form(_ model: IdentifyModel) -> some View {
        @Bindable var model = model

        return List {
            Section {
                scopeRow(
                    title: L10n.t("全部短片", language),
                    selected: model.scopeAll
                ) {
                    model.scopeAll = true
                }
                scopeRow(
                    title: model.scopePaths.isEmpty
                        ? L10n.t("指定文件夹", language)
                        : L10n.t("指定文件夹（{count} 个）", language, ["count": model.scopePaths.count]),
                    selected: !model.scopeAll
                ) {
                    model.scopeAll = false
                }
                if !model.scopeAll {
                    Button {
                        showPathPicker = true
                    } label: {
                        Label(
                            model.scopePaths.isEmpty
                                ? L10n.t("选择文件夹", language)
                                : L10n.t("已选 {count} 个，点击修改", language, ["count": model.scopePaths.count]),
                            systemImage: "folder"
                        )
                        .font(.footnote)
                    }
                }
            } header: {
                Text(L10n.t("识别范围", language))
            } footer: {
                Text(L10n.t("按文件名自动匹配元数据；选择文件夹则只识别该目录内的短片。", language))
            }

            sourceSection(model)

            Section {
                Toggle(L10n.t("自动设置封面", language), isOn: $model.options.setCoverImage)
                Toggle(L10n.t("标记为已整理", language), isOn: $model.options.setOrganized)
                Text(L10n.t("识别成功后将短片标记为 organized", language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle(L10n.t("跳过多个匹配", language), isOn: $model.options.skipMultipleMatches)
                Text(L10n.t("多个结果匹配时跳过，避免写错元数据", language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle(L10n.t("跳过单名演员", language), isOn: $model.options.skipSingleNamePerformers)

                Button {
                    Task { await model.submit() }
                } label: {
                    HStack(spacing: 8) {
                        if model.isSubmitting {
                            ProgressView()
                        } else {
                            Image(systemName: "play.fill")
                                .accessibilityHidden(true)
                        }
                        Text(model.isSubmitting
                             ? L10n.t("提交中…", language)
                             : L10n.t("开始批量识别", language))
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isSubmitting)
            } header: {
                Text(L10n.t("识别选项", language))
            } footer: {
                Text(L10n.t("识别在 Stash 后台任务中运行，提交后可在「Stash 扫描」页的任务列表查看进度。", language))
            }
        }
        .toast($model.toastMessage, isError: model.toastIsError)
        .sheet(isPresented: $showPathPicker) {
            IdentifyPathPicker(paths: model.libraryPaths, selection: model.scopePaths) {
                model.applyPaths($0)
            }
            .environment(settings)
        }
    }

    // MARK: - 来源

    @ViewBuilder
    private func sourceSection(_ model: IdentifyModel) -> some View {
        Section {
            if !model.hasAnySource {
                Text(L10n.t("服务器未配置任何刮削器或 Stash-box", language))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                if !model.scrapers.isEmpty {
                    Text(L10n.t("刮削器", language))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(model.scrapers) { scraper in
                        sourceRow(
                            title: scraper.name,
                            detail: "",
                            selected: model.selectedScraperIDs.contains(scraper.id)
                        ) {
                            model.toggleScraper(scraper.id)
                        }
                    }
                }
                if !model.stashBoxes.isEmpty {
                    Text("Stash-box")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(model.stashBoxes) { box in
                        sourceRow(
                            title: box.displayName,
                            detail: box.endpoint,
                            selected: model.selectedBoxEndpoints.contains(box.endpoint)
                        ) {
                            model.toggleBox(box.endpoint)
                        }
                    }
                }
                HStack(spacing: 16) {
                    Button(L10n.t("全选", language)) { model.selectAllSources() }
                    Button(L10n.t("清空", language)) { model.clearSources() }
                }
                .font(.footnote)
                .buttonStyle(.borderless)
            }
        } header: {
            Text(L10n.t("识别来源", language))
        } footer: {
            Text(L10n.t("按勾选顺序匹配，第一个命中即采用（可多选）。", language))
        }
    }

    private func scopeRow(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
        }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private func sourceRow(
        title: String,
        detail: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if !detail.isEmpty {
                        Text(detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// 识别范围文件夹多选：搜索 + 全选 / 清空 + 路径短名。
private struct IdentifyPathPicker: View {
    let paths: [String]
    let onApply: (Set<String>) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(SettingsStore.self) private var settings

    @State private var chosen: Set<String>
    @State private var query = ""

    private var language: AppLanguage { settings.language }

    init(paths: [String], selection: Set<String>, onApply: @escaping (Set<String>) -> Void) {
        self.paths = paths
        self.onApply = onApply
        _chosen = State(initialValue: selection)
    }

    private var visible: [String] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !term.isEmpty else { return paths }
        return paths.filter { $0.lowercased().contains(term) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Button(L10n.t("全选", language)) { chosen = Set(paths) }
                        Button(L10n.t("清空", language)) { chosen.removeAll() }
                        Spacer()
                        Text(L10n.t("已选 {count} 个", language, ["count": chosen.count]))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }

                Section {
                    ForEach(visible, id: \.self) { path in
                        Button {
                            if chosen.contains(path) {
                                chosen.remove(path)
                            } else {
                                chosen.insert(path)
                            }
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: chosen.contains(path) ? "checkmark.circle.fill" : "circle")
                                    .accessibilityHidden(true)
                                    .foregroundStyle(chosen.contains(path) ? Color.accentColor : Color.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(IdentifyModel.shortPath(path))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(path)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .accessibilityAddTraits(chosen.contains(path) ? [.isSelected] : [])
                    }
                } footer: {
                    if visible.isEmpty {
                        Text(L10n.t("没有匹配的文件夹", language))
                    }
                }
            }
            .searchable(text: $query, prompt: L10n.t("搜索文件夹", language))
            .navigationTitle(L10n.t("选择识别文件夹（可多选）", language))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("取消", language)) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        onApply(chosen)
                        dismiss()
                    } label: {
                        Text(L10n.t("确定（{count} 个）", language, ["count": chosen.count]))
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }
}
