import SwiftUI

/// 工作室新建 / 编辑（对齐 Flutter 的 `StudioForm`）。
///
/// 上级工作室用单选面板；清空上级会提交 `parent_id: null`（空串会被服务端
/// 当成非法 ID）。编辑态只提交差异字段。
struct StudioEditView: View {
    let studioID: String?
    var onChanged: () -> Void = {}

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var draft = StudioDraft()
    @State private var loaded: Studio?
    @State private var studioOptions: [Studio] = []
    @State private var tagOptions: [Tag] = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage = ""
    @State private var showParentPicker = false
    @State private var showTagPicker = false

    private var isNew: Bool { studioID == nil }

    /// 上级候选：排除自己与自己的直接子工作室，避免成环。
    private var parentOptions: [Studio] {
        let childIDs = Set((loaded?.childStudios ?? []).map(\.id))
        return studioOptions.filter { $0.id != studioID && !childIDs.contains($0.id) }
    }

    var body: some View {
        Form {
            Section("基本信息") {
                TextField(isNew ? "名称（必填）" : "名称", text: $draft.name)
                TextEditor(text: $draft.aliasText)
                    .frame(minHeight: 60)
                    .font(.footnote)
                    .overlay(alignment: .topLeading) {
                        if draft.aliasText.isEmpty {
                            Text("别名，每行一个")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .allowsHitTesting(false)
                        }
                    }
                Button {
                    showParentPicker = true
                } label: {
                    HStack {
                        Text("上级工作室")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(parentLabel)
                            .foregroundStyle(draft.parentID.isEmpty ? .secondary : .primary)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                Toggle("收藏", isOn: $draft.favorite)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("评分")
                        Spacer()
                        Text(draft.rating100 > 0 ? Formatters.rating(draft.rating100) : "未评分")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(draft.rating100) },
                            set: { draft.rating100 = Int($0.rounded()) }
                        ),
                        in: 0...100,
                        step: 5
                    )
                }
            }

            Section("链接（每行一个 URL）") {
                TextEditor(text: $draft.urlsText)
                    .frame(minHeight: 70)
                    .font(.footnote.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            Section(header: Text(L10n.t("标签（{count}）", settings.language, ["count": draft.tagIDs.count]))) {
                tagChips
                Button("选择标签") { showTagPicker = true }
            }

            Section("简介与其他") {
                TextEditor(text: $draft.details)
                    .frame(minHeight: 100)
                Toggle("忽略自动打标", isOn: $draft.ignoreAutoTag)
            }

            if let studio = loaded {
                Section("服务端统计") {
                    InfoRow("短片", "\(studio.sceneCount)")
                    InfoRow("图片", "\(studio.imageCount)")
                    InfoRow("演员", "\(studio.performerCount)")
                    InfoRow("子工作室", "\(studio.childStudios.count)")
                    if !studio.createdAt.isEmpty {
                        InfoRow("创建时间", Formatters.time(studio.createdAt))
                    }
                    if !studio.updatedAt.isEmpty {
                        InfoRow("更新时间", Formatters.time(studio.updatedAt))
                    }
                }
            }

            if !errorMessage.isEmpty {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            if !isNew {
                Section {
                    Text(L10n.t(
                        "本次将提交 {count} 个改动字段；未改动的字段不会发送。",
                        settings.language,
                        ["count": draft.input(isNew: false).count]
                    ))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(isNew ? "添加工作室" : "编辑工作室")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task { await save() }
                } label: {
                    Text(isSaving ? "保存中…" : (isNew ? "创建" : "保存"))
                }
                .disabled(isSaving || isLoading)
            }
        }
        .task { await load() }
        .interactiveDismissDisabled(isSaving)
        .sheet(isPresented: $showParentPicker) {
            SingleSelectSheet(
                title: "选择上级工作室",
                options: [SelectOption(id: "", name: "无")] + parentOptions.map {
                    SelectOption(id: $0.id, name: $0.name)
                },
                selectedID: draft.parentID.isEmpty ? nil : draft.parentID
            ) { id in
                draft.parentID = id
            }
        }
        .sheet(isPresented: $showTagPicker) {
            MultiSelectSheet(
                title: "选择标签",
                options: tagOptions.map { SelectOption(id: $0.id, name: $0.name) },
                selected: draft.tagIDs
            ) { picks in
                draft.tagIDs = picks
            }
        }
        .overlay {
            if isLoading {
                ProgressView()
            }
        }
    }

    private var parentLabel: String {
        guard !draft.parentID.isEmpty else { return "无" }
        if let parent = loaded, parent.parentID == draft.parentID, !parent.parentName.isEmpty {
            return parent.parentName
        }
        return studioOptions.first { $0.id == draft.parentID }?.name ?? draft.parentID
    }

    @ViewBuilder
    private var tagChips: some View {
        if draft.tagIDs.isEmpty {
            Text("未选择")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            FlowLayout(spacing: 6) {
                ForEach(draft.tagIDs.sorted(), id: \.self) { id in
                    HStack(spacing: 5) {
                        Text(tagOptions.first { $0.id == id }?.name ?? id)
                            .font(.caption)
                        Button {
                            draft.tagIDs.remove(id)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color(.secondarySystemBackground), in: Capsule())
                }
            }
        }
    }

    // MARK: - 加载与保存

    private func load() async {
        isLoading = true
        defer { isLoading = false }

        if let id = studioID {
            do {
                guard let studio = try await session.api.studio(id: id) else {
                    errorMessage = "加载失败"
                    return
                }
                loaded = studio
                draft = StudioDraft(studio: studio)
            } catch {
                errorMessage = L10n.t("加载失败：{error}", settings.language, ["error": describeError(error)])
                return
            }
        }

        do {
            let options = try await session.filterOptions.load(session.api)
            studioOptions = options.studios
            tagOptions = options.tags
        } catch {
            studioOptions = []
            tagOptions = []
        }
    }

    private func save() async {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "工作室名称不能为空"
            return
        }
        let fields = draft.input(isNew: isNew)
        if !isNew, fields.isEmpty {
            dismiss()
            return
        }

        isSaving = true
        errorMessage = ""
        defer { isSaving = false }
        do {
            if let id = studioID {
                try await session.api.updateStudio(id: id, fields: fields)
            } else {
                var extra = fields
                extra.removeValue(forKey: "name")
                _ = try await session.api.createStudio(name: name, extra: extra)
                await session.filterOptions.invalidate()
                await session.search.invalidate()
            }
            onChanged()
            dismiss()
        } catch {
            errorMessage = L10n.t("保存失败：{error}", settings.language, ["error": describeError(error)])
        }
    }
}
