import SwiftUI
import UIKit

/// 短片详情：封面、基本信息、工作室、演员、链接、文件、标签、简介。
/// 操作（编辑 / 削刮 / 生成封面 / 合并）都在标题下的按钮行，工具栏不放入口；简介默认折叠。
/// 工作室 / 演员 / 标签可点进对应详情，跳转由宿主栈决定（资料库页与短片页共用资料库路由）。
struct SceneDetailView: View {
    let sceneID: String
    var onChanged: () -> Void = {}
    var openPerformer: (String) -> Void = { _ in }
    var openStudio: (String) -> Void = { _ in }
    var openTag: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @State private var model: SceneDetailModel?
    @State private var showResetConfirm = false
    @State private var showScrape = false
    @State private var showMerge = false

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
                let created = SceneDetailModel(
                    sceneID: sceneID,
                    api: session.api,
                    search: session.search
                )
                model = created
                await created.load()
            }
        }
    }

    @ViewBuilder
    private func content(model: SceneDetailModel) -> some View {
        @Bindable var model = model

        Group {
            if model.isLoading, model.scene == nil {
                StatusView(isLoading: true, message: "")
            } else if let scene = model.scene {
                detail(scene: scene, model: model)
            } else {
                StatusView(
                    message: model.errorMessage.isEmpty ? "加载失败" : model.errorMessage,
                    onRetry: { Task { await model.load() } }
                )
            }
        }
        .navigationTitle(model.scene?.title ?? "短片详情")
        .navigationBarTitleDisplayMode(.inline)
        .toast($model.toastMessage, isError: model.toastIsError)
        .sheet(isPresented: $showScrape) {
            if let scene = model.scene {
                ScrapeView(
                    kind: .scene,
                    targetID: scene.id,
                    targetTitle: scene.displayTitle
                ) { message in
                    Task { await model.load() }
                    onChanged()
                    model.showToast(message)
                }
            }
        }
        .sheet(isPresented: $showMerge) {
            if let scene = model.scene {
                SceneMergeView(
                    targetID: scene.id,
                    targetTitle: scene.displayTitle
                ) { message in
                    Task { await model.load() }
                    onChanged()
                    model.showToast(message)
                }
            }
        }
        .confirmationDialog("重置已看", isPresented: $showResetConfirm, titleVisibility: .visible) {
            Button("重置", role: .destructive) {
                Task {
                    await model.resetPlays()
                    onChanged()
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将已看次数清零？")
        }
    }

    /// 标题下操作行的按钮文案：等宽、单行，四字标题也放得下。
    private func actionLabel(_ text: String) -> some View {
        Text(text)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity)
    }

    private func detail(scene: Scene, model: SceneDetailModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                cover(scene: scene, model: model)

                VStack(alignment: .leading, spacing: 8) {
                    Text(scene.displayTitle)
                        .font(.title3.weight(.bold))
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 6) {
                        NavigationLink {
                            SceneEditView(sceneID: scene.id) {
                                Task { await model.load() }
                                onChanged()
                            }
                        } label: {
                            actionLabel("编辑")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            showScrape = true
                        } label: {
                            actionLabel("削刮")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            Task { await model.generateCover() }
                        } label: {
                            actionLabel("生成封面")
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.isBusy)

                        Button {
                            showMerge = true
                        } label: {
                            actionLabel("合并")
                        }
                        .buttonStyle(.bordered)
                    }
                    .font(.subheadline)

                    SectionTitle("基本信息")
                    if !scene.date.isEmpty { InfoRow("日期", scene.date) }
                    if scene.rating100 > 0 { InfoRow("评分", Formatters.rating(scene.rating100)) }
                    InfoRow("O 计数", "\(scene.oCounter)")
                    InfoRow("已看次数", "\(scene.playCount)")

                    if let studio = scene.studio, !studio.name.isEmpty {
                        SectionTitle("工作室")
                        Button {
                            openStudio(studio.id)
                        } label: {
                            Text(studio.name)
                                .underline()
                                .font(.subheadline)
                                .foregroundStyle(.tint)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("打开工作室详情")
                    }

                    if !scene.performers.isEmpty {
                        SectionTitle(L10n.t(
                            "演员（{count}）",
                            settings.language,
                            ["count": scene.performers.count]
                        ))
                        FlowLayout(spacing: 8) {
                            ForEach(scene.performers) { performer in
                                let age = performer.ageAt(sceneDate: scene.date)
                                TapChip(
                                    label: age.isEmpty ? performer.name : "\(performer.name) · \(age)",
                                    kind: .performer
                                ) {
                                    openPerformer(performer.id)
                                }
                            }
                        }
                    }

                    if !scene.urls.isEmpty {
                        SectionTitle("URL")
                        ForEach(scene.urls, id: \.self) { url in
                            Text(url)
                                .font(.caption)
                                .foregroundStyle(.tint)
                                .lineLimit(2)
                                .textSelection(.enabled)
                        }
                    }

                    if !scene.files.isEmpty {
                        SectionTitle("文件")
                        ForEach(scene.files) { file in
                            fileRow(file: file, model: model)
                            Divider()
                        }
                    }

                    if !scene.tags.isEmpty {
                        SectionTitle(L10n.t(
                            "标签（{count}）",
                            settings.language,
                            ["count": scene.tags.count]
                        ))
                        FlowLayout(spacing: 8) {
                            ForEach(scene.tags) { tag in
                                TapChip(label: tag.name) { openTag(tag.id) }
                            }
                        }
                    }

                    if !scene.details.isEmpty {
                        FoldSection("简介") {
                            Text(scene.details)
                                .font(.subheadline)
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .background(Color(.systemGroupedBackground))
    }

    private func cover(scene: Scene, model: SceneDetailModel) -> some View {
        ZStack {
            Color.black
            RemoteImage(rawPath: scene.coverPath, contentMode: .fit)
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .overlay(alignment: .bottomLeading) {
            HStack(spacing: 8) {
                coverAction(
                    systemImage: "eye",
                    label: "看过",
                    disabled: model.isBusy
                ) {
                    Task {
                        await model.markPlayed()
                        onChanged()
                    }
                }
                coverAction(
                    systemImage: "arrow.counterclockwise",
                    label: "清除已看",
                    disabled: model.isBusy || scene.playCount <= 0
                ) {
                    showResetConfirm = true
                }
            }
            .padding(10)
        }
        .overlay(alignment: .bottomTrailing) {
            coverAction(
                systemImage: scene.organized ? "star.fill" : "star",
                label: scene.organized ? "取消收藏" : "收藏",
                disabled: model.isBusy,
                tint: scene.organized ? Color(red: 1.0, green: 0.62, blue: 0.04) : .white
            ) {
                Task {
                    await model.toggleFavorite()
                    onChanged()
                }
            }
            .padding(10)
        }
    }

    private func coverAction(
        systemImage: String,
        label: String,
        disabled: Bool,
        tint: Color = .white,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(.black.opacity(disabled ? 0.25 : 0.5), in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(label)
    }

    private func fileRow(file: SceneFile, model: SceneDetailModel) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                UIPasteboard.general.string = file.path
                model.showToast("路径已复制")
            } label: {
                Text(file.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
            }
            .buttonStyle(.plain)

            HStack(spacing: 8) {
                Text(metaText(for: file))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                if model.primaryFileID == file.id {
                    Text("★ 默认文件")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tint)
                } else {
                    Button("设为默认") {
                        Task { await model.setPrimaryFile(file.id) }
                    }
                    .font(.caption2)
                    .buttonStyle(.borderless)
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func metaText(for file: SceneFile) -> String {
        let language = settings.language
        var parts: [String] = []
        if file.size > 0 {
            parts.append(L10n.t("大小 {size}", language, ["size": Formatters.fileSize(file.size)]))
        }
        if file.duration > 0 {
            parts.append(L10n.t("时长 {duration}", language, ["duration": Formatters.duration(file.duration)]))
        }
        if !file.modTime.isEmpty {
            parts.append(L10n.t("修改 {time}", language, ["time": Formatters.time(file.modTime)]))
        }
        return parts.joined(separator: " · ")
    }
}

/// 简单的流式布局（演员 / 标签胶囊），避免依赖第三方 FlowLayout。
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: proposal.width ?? x, height: y + rowHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Void
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
