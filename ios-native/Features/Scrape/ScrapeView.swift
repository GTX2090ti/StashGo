import SwiftUI

/// 刮削页（短片 / 演员 / 工作室通用）。
///
/// 流程与 Flutter 的 `scrape_page.dart` 一致：
/// 选择方式 → 选刮削源 → 启动刮削 → 结果列表 → 预览 → 应用写回。
/// 只调用 Stash 的 GraphQL 与外部图片 URL，客户端不做任何抓取解析。
struct ScrapeView: View {
    let kind: ScrapeKind
    let targetID: String
    let targetTitle: String
    var onApplied: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var model: ScrapeModel?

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
                let created = ScrapeModel(
                    kind: kind,
                    targetID: targetID,
                    targetTitle: targetTitle,
                    api: session.api
                )
                model = created
                await created.loadSources()
            }
        }
    }

    @ViewBuilder
    private func content(_ model: ScrapeModel) -> some View {
        @Bindable var model = model

        NavigationStack {
            Group {
                if model.previewIndex != nil {
                    preview(model)
                } else {
                    picker(model)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle(title(model))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .toast($model.toastMessage, isError: model.toastIsError)
        }
    }

    private func title(_ model: ScrapeModel) -> String {
        if model.previewIndex != nil { return "刮削结果预览" }
        return model.started ? "刮削结果" : "元数据刮削"
    }

    // MARK: - 选择源 / 结果

    private func picker(_ model: ScrapeModel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if model.started {
                    if !model.isLoading {
                        results(model)
                    }
                } else {
                    sourcePicker(model)
                }

                if model.isLoading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("刮削中…")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                }

                if !model.errorMessage.isEmpty {
                    Text(model.errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Color(red: 0.9, green: 0.33, blue: 0.24))
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func sourcePicker(_ model: ScrapeModel) -> some View {
        @Bindable var model = model

        if kind == .studio {
            Text("工作室刮削：通过 Stash-box 按名称匹配")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            Picker("刮削方式", selection: $model.mode) {
                ForEach(ScrapeModel.Mode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }

        switch model.mode {
        case .fragment:
            fragmentPicker(model)
        case .name:
            namePicker(model)
        case .url:
            urlPicker(model)
        }
    }

    @ViewBuilder
    private func fragmentPicker(_ model: ScrapeModel) -> some View {
        Text("片段削刮：以当前条目的已有信息为上下文削刮")
            .font(.footnote)
            .foregroundStyle(.secondary)

        ForEach(model.segmentSources) { scraper in
            sourceRow(label: scraper.name, disabled: model.isLoading) {
                Task { await model.scrapeFragment(scraper) }
            }
        }

        if kind == .performer, !model.boxes.isEmpty {
            Text("Stash-box（用当前演员名字搜索）")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
            ForEach(Array(model.boxes.enumerated()), id: \.offset) { index, box in
                sourceRow(
                    label: "\(box.displayName)（Stash-box）",
                    disabled: model.isLoading
                ) {
                    Task { await model.scrapeBoxFragment(box, index: index) }
                }
            }
        }

        if model.segmentSources.isEmpty,
           !(kind == .performer && !model.boxes.isEmpty) {
            Text("服务端未返回支持片段削刮的刮削器")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func namePicker(_ model: ScrapeModel) -> some View {
        @Bindable var model = model

        TextField(
            L10n.t(
                "输入{kind}名称关键词",
                settings.language,
                ["kind": L10n.t(kind.displayName, settings.language)]
            ),
            text: $model.query
        )
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textFieldStyle(.roundedBorder)

        let term = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        ForEach(model.querySources) { source in
            sourceRow(
                label: source.label,
                disabled: model.isLoading || term.isEmpty
            ) {
                Task { await model.scrapeQuery(source) }
            }
        }

        if model.querySources.isEmpty {
            Text("未找到可用刮削源（无 Stash-box 且无本地刮削器）")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func urlPicker(_ model: ScrapeModel) -> some View {
        @Bindable var model = model

        TextField("https://example.com/xxx", text: $model.url)
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .textFieldStyle(.roundedBorder)

        Button {
            Task { await model.scrapeURL() }
        } label: {
            Text("开始削刮")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(model.isLoading || model.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

        Text("需要刮削器支持 URL 类型削刮。")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func results(_ model: ScrapeModel) -> some View {
        if model.resultCount == 0 {
            if model.errorMessage.isEmpty, !model.isLoading {
                Text("没有刮削到结果")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else {
            ForEach(Array(0..<model.resultCount), id: \.self) { index in
                resultRow(model, index: index)
            }
        }

        Button {
            model.reset()
        } label: {
            Text("换削刮器")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .padding(.top, 4)
    }

    private func resultRow(_ model: ScrapeModel, index: Int) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.resultTitle(at: index))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                let subtitle = model.resultSubtitle(at: index)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button("查看") {
                model.previewIndex = index
            }
            .font(.caption)
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
    }

    private func sourceRow(
        label: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.subheadline)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("削刮", action: action)
                .font(.caption)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(disabled)
        }
        .padding(10)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - 预览

    @ViewBuilder
    private func preview(_ model: ScrapeModel) -> some View {
        @Bindable var model = model

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    Task {
                        if await model.apply() {
                            onApplied(model.applyMessage)
                            dismiss()
                        }
                    }
                } label: {
                    Text(model.isApplying ? "应用中…" : "应用并写回")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isApplying || model.previewRows.isEmpty)

                if !model.previewImageReference.isEmpty {
                    AsyncImage(url: URL(string: model.previewImageReference)) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        case .failure:
                            Color(.secondarySystemGroupedBackground)
                                .overlay {
                                    Image(systemName: "photo")
                                        .foregroundStyle(.secondary)
                                }
                        default:
                            Color(.secondarySystemGroupedBackground)
                                .overlay { ProgressView() }
                        }
                    }
                    .frame(height: 180)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Toggle("应用图片（下载后转为 base64 写入）", isOn: $model.includeImage)
                    .font(.footnote)

                Text(L10n.t("将写入 {count} 个字段", settings.language, ["count": model.previewRows.count]))
                    .font(.subheadline.weight(.semibold))

                ForEach(Array(model.previewRows.enumerated()), id: \.offset) { _, row in
                    Text(row)
                        .font(.footnote)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(
                            Color(.secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                }

                Text("空字段不会写入，库内不存在的演员 / 标签 / 工作室将自动创建。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if kind != .studio {
                    Text("标签与本地已有标签取并集，不会覆盖已保存的标签。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if kind == .scene {
                    Text("本地已有工作室时默认保留，不覆盖工作室。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !model.applyMessage.isEmpty {
                    Text(model.applyMessage)
                        .font(.footnote)
                        .foregroundStyle(
                            model.applyFailed
                                ? Color(red: 0.9, green: 0.33, blue: 0.24)
                                : Color(red: 0.21, green: 0.78, blue: 0.48)
                        )
                }

                Button {
                    model.previewIndex = nil
                } label: {
                    Text("返回结果")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(16)
        }
    }
}
