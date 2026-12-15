import SwiftUI

/// Stash 任务页：扫描 / 生成 / 清理 / 自动打标签 + 实时任务列表。
///
/// 与 Flutter 的 `stash_tasks_page.dart` 对齐：开关选项按服务端 introspection
/// 是否支持来显示，提交后立刻刷新任务队列，之后每 5 秒自动刷新一次。
struct TasksView: View {
    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @State private var model: TasksModel?
    @State private var showPathPicker = false

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .task {
            guard model == nil else { return }
            let created = TasksModel(api: session.api)
            model = created
            await created.start()
        }
    }

    @ViewBuilder
    private func content(_ model: TasksModel) -> some View {
        @Bindable var model = model

        List {
            scanSection(model)
            if model.canGenerate { generateSection(model) }
            if model.canClean { cleanSection(model) }
            if model.canAutoTag { autoTagSection(model) }
            jobsSection(model)
        }
        .navigationTitle("Stash 任务")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model.refreshJobs() }
                } label: {
                    if model.isLoadingJobs {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(model.isLoadingJobs)
                .accessibilityLabel("立即刷新")
            }
        }
        .refreshable { await model.load() }
        .sheet(isPresented: $showPathPicker) {
            ScanPathPicker(
                paths: model.libraryPaths,
                selection: model.scanPaths
            ) { chosen in
                model.applyScanPaths(chosen)
            }
        }
        .toast($model.toastMessage, isError: model.toastIsError)
    }

    // MARK: - 扫描

    @ViewBuilder
    private func scanSection(_ model: TasksModel) -> some View {
        @Bindable var model = model

        Section {
            if model.libraryPaths.isEmpty {
                Text("没有读到媒体库路径，将扫描全部文件夹。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Button {
                    showPathPicker = true
                } label: {
                    HStack {
                        Text("扫描范围").foregroundStyle(.primary)
                        Spacer()
                        Text(
                            model.scanPaths.isEmpty
                                ? L10n.t("全部文件夹", settings.language)
                                : L10n.t("已选 {count} 个文件夹", settings.language, ["count": model.scanPaths.count])
                        )
                        .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .accessibilityHidden(true)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                if !model.scanPaths.isEmpty {
                    Text("未勾选任何文件夹时扫描全部；勾选后只扫描所选文件夹。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if model.showsRescan {
                Toggle("强制重新扫描", isOn: $model.scan.rescan)
                Text("即使文件修改时间未变也重新处理，耗时更长。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if model.showsUseFileMetadata {
                Toggle("使用文件元数据", isOn: $model.scan.useFileMetadata)
                Text("从文件读取分辨率、时长等元数据，更准确但较慢。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Toggle("生成封面", isOn: $model.scan.generateCovers)
            Toggle("生成视频预览", isOn: $model.scan.generatePreviews)
            Toggle("生成图片预览", isOn: $model.scan.generateImagePreviews)
            Toggle("生成感知哈希", isOn: $model.scan.generatePhashes)
            Toggle("生成预览缩略图", isOn: $model.scan.generateSpritePreviews)

            submitButton(
                model.scanPaths.isEmpty
                    ? L10n.t("开始扫描（全部文件夹）", settings.language)
                    : L10n.t("开始扫描（{count} 个文件夹）", settings.language, ["count": model.scanPaths.count]),
                systemImage: "doc.text.magnifyingglass",
                isBusy: model.isSubmitting
            ) {
                await model.submitScan()
            }
        } header: {
            Text("扫描")
        } footer: {
            Text("扫描 Stash 配置的媒体目录，把新增 / 变更的短片与图片入库。")
        }
    }

    // MARK: - 生成

    @ViewBuilder
    private func generateSection(_ model: TasksModel) -> some View {
        @Bindable var model = model

        Section {
            Toggle("覆盖已存在", isOn: $model.generate.overwrite)
            Text("关闭时只补缺失的素材。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Toggle("封面", isOn: $model.generate.covers)
            Toggle("视频预览", isOn: $model.generate.previews)
            Toggle("图片预览", isOn: $model.generate.imagePreviews)
            Toggle("感知哈希", isOn: $model.generate.phashes)
            Toggle("预览缩略图", isOn: $model.generate.sprites)
            Toggle("交互热图", isOn: $model.generate.heatmaps)

            DisclosureGroup("更多类型") {
                Toggle("标记图像", isOn: $model.generate.markers)
                Toggle("标记图片预览", isOn: $model.generate.markerImagePreviews)
                Toggle("标记截图", isOn: $model.generate.markerScreenshots)
                Toggle("转码", isOn: $model.generate.transcodes)
                Toggle("图片感知哈希", isOn: $model.generate.imagePhashes)
                Toggle("图片缩略图", isOn: $model.generate.imageThumbnails)
                Toggle("片段预览", isOn: $model.generate.clipPreviews)
            }

            submitButton("开始生成", systemImage: "sparkles", isBusy: model.isSubmitting) {
                await model.submitGenerate()
            }
        } header: {
            Text("生成")
        } footer: {
            Text("为已有媒体按类别生成封面 / 视频预览等，适合升级后补充素材。")
        }
    }

    // MARK: - 清理

    @ViewBuilder
    private func cleanSection(_ model: TasksModel) -> some View {
        @Bindable var model = model

        Section {
            Toggle("仅预览（不实际删除）", isOn: $model.cleanDryRun)
            Text("先以预览方式查看要清理的内容，确认后再关闭预览执行。")
                .font(.footnote)
                .foregroundStyle(.secondary)
            submitButton(
                model.cleanDryRun ? "预览清理" : "执行清理",
                systemImage: "trash.slash",
                isBusy: model.isSubmitting
            ) {
                await model.submitClean()
            }
            .foregroundStyle(model.cleanDryRun ? Color.accentColor : Color.red)
        } header: {
            Text("清理")
        } footer: {
            Text("删除孤儿媒体文件等垃圾数据，释放空间。")
        }
    }

    // MARK: - 自动打标签

    @ViewBuilder
    private func autoTagSection(_ model: TasksModel) -> some View {
        @Bindable var model = model

        Section {
            Toggle("演员", isOn: $model.autoTag.performers)
            Toggle("工作室", isOn: $model.autoTag.studios)
            Toggle("标签", isOn: $model.autoTag.tags)
            submitButton("开始自动打标签", systemImage: "tag", isBusy: model.isSubmitting) {
                await model.submitAutoTag()
            }
        } header: {
            Text("自动打标签")
        } footer: {
            Text("按路径规则把演员 / 工作室 / 标签自动关联到短片。")
        }
    }

    // MARK: - 任务列表

    @ViewBuilder
    private func jobsSection(_ model: TasksModel) -> some View {
        Section {
            if !model.supportsJobs {
                Text("当前 Stash 版本较旧（无 Job 任务系统），不显示任务列表；扫描提交后请到 Stash 网页端查看进度。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                if !model.jobsError.isEmpty {
                    Text(L10n.t("加载失败：{error}", settings.language, ["error": model.jobsError]))
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                if model.jobs.isEmpty {
                    Text(model.isLoadingJobs ? "正在读取任务队列…" : "暂无任务")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(model.jobs) { job in
                    jobRow(job)
                }
            }
        } header: {
            HStack {
                Text("当前任务")
                Spacer()
                Text(model.supportsJobs ? "每 5 秒自动刷新" : "")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func jobRow(_ job: Job) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: Self.symbol(for: job))
                .accessibilityHidden(true)
                .foregroundStyle(Self.tint(for: job))
            VStack(alignment: .leading, spacing: 3) {
                Text(job.displayTitle)
                    .lineLimit(1)
                Text(job.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if job.statusKind == .running || job.statusKind == .ready,
                   let fraction = job.progressFraction {
                    ProgressView(value: fraction)
                }
            }
            Spacer(minLength: 0)
            Text(job.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private static func symbol(for job: Job) -> String {
        switch job.statusKind {
        case .running: return "hourglass"
        case .finished: return "checkmark.circle"
        case .failed: return "exclamationmark.circle"
        case .cancelled: return "xmark.circle"
        case .ready, nil: return "clock"
        }
    }

    private static func tint(for job: Job) -> Color {
        switch job.statusKind {
        case .finished: return .green
        case .failed: return .red
        case .cancelled: return .gray
        default: return .secondary
        }
    }

    private func submitButton(
        _ title: String,
        systemImage: String,
        isBusy: Bool,
        action: @escaping () async -> Void
    ) -> some View {
        Button {
            Task { await action() }
        } label: {
            HStack {
                if isBusy {
                    ProgressView()
                } else {
                    Image(systemName: systemImage)
                    .accessibilityHidden(true)
                }
                Text(isBusy ? "提交中…" : title)
            }
        }
        .disabled(isBusy)
    }
}

/// 扫描范围多选：搜索 + 全选 / 清空 + 路径短名 + 完整路径副标题。
private struct ScanPathPicker: View {
    let paths: [String]
    let onApply: (Set<String>) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(SettingsStore.self) private var settings
    @State private var chosen: Set<String>
    @State private var query = ""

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
                                Text(TasksModel.shortPath(path))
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
            }
            .searchable(text: $query, prompt: "搜索文件夹")
            .navigationTitle("选择扫描文件夹")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu("全选") {
                        Button("全选") { chosen = Set(paths) }
                        Button("清空", role: .destructive) { chosen.removeAll() }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        onApply(chosen)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
                ToolbarItem(placement: .bottomBar) {
                    Text(L10n.t("已选 {count} 个", settings.language, ["count": chosen.count]))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
