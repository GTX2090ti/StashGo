import SwiftUI

/// 集合新建 / 编辑（对齐 Flutter 的 `GroupCreatePage`）。
///
/// 新建只带非空字段；编辑整份提交（与 Flutter 的 `updateGroup` 一致），
/// 清空工作室会用 `studio_id: null`。
struct GroupEditView: View {
    let group: SceneGroup?
    var onChanged: () -> Void = {}

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var draft: GroupDraft
    @State private var studioOptions: [Studio] = []
    @State private var tagOptions: [Tag] = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage = ""
    @State private var showStudioPicker = false
    @State private var showTagPicker = false

    init(group: SceneGroup?, onChanged: @escaping () -> Void = {}) {
        self.group = group
        self.onChanged = onChanged
        _draft = State(initialValue: group.map { GroupDraft(group: $0) } ?? GroupDraft())
    }

    private var isNew: Bool { group == nil }

    var body: some View {
        Form {
            Section("基本信息") {
                TextField(isNew ? "名称（必填）" : "名称", text: $draft.name)
                TextField("日期（yyyy-MM-dd）", text: dashedBinding)
                    .keyboardType(.numbersAndPunctuation)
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
                Button {
                    showStudioPicker = true
                } label: {
                    HStack {
                        Text("工作室")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(studioLabel)
                            .foregroundStyle(draft.studioID.isEmpty ? .secondary : .primary)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            }

            Section(header: Text(L10n.t("标签（{count}）", settings.language, ["count": draft.tagIDs.count]))) {
                tagChips
                Button("选择标签") { showTagPicker = true }
            }

            Section("其他信息") {
                TextField("别名", text: $draft.aliasText)
                TextField("导演", text: $draft.director)
                TextEditor(text: $draft.urlsText)
                    .frame(minHeight: 60)
                    .font(.footnote.monospaced())
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .overlay(alignment: .topLeading) {
                        if draft.urlsText.isEmpty {
                            Text("网址，每行一个")
                                .font(.footnote)
                                .foregroundStyle(.tertiary)
                                .padding(.top, 8)
                                .allowsHitTesting(false)
                        }
                    }
                TextEditor(text: $draft.synopsis)
                    .frame(minHeight: 90)
            }

            if !errorMessage.isEmpty {
                Section {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(isNew ? "添加集合" : "编辑集合")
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
        .sheet(isPresented: $showStudioPicker) {
            SingleSelectSheet(
                title: "选择工作室",
                options: [SelectOption(id: "", name: "无")] + studioOptions.map {
                    SelectOption(id: $0.id, name: $0.name)
                },
                selectedID: draft.studioID.isEmpty ? nil : draft.studioID
            ) { id in
                draft.studioID = id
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

    private var studioLabel: String {
        guard !draft.studioID.isEmpty else { return "未设置" }
        if let current = group?.studio, current.id == draft.studioID {
            return current.name
        }
        return studioOptions.first { $0.id == draft.studioID }?.name ?? draft.studioID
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

    private var dashedBinding: Binding<String> {
        Binding(
            get: { draft.date },
            set: { draft.date = Formatters.dashedDate($0) }
        )
    }

    // MARK: - 加载与保存

    private func load() async {
        isLoading = true
        defer { isLoading = false }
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
            errorMessage = "集合名称不能为空"
            return
        }

        isSaving = true
        errorMessage = ""
        defer { isSaving = false }
        do {
            if let group {
                try await session.api.updateGroup(id: group.id, fields: draft.updateFields())
            } else {
                var extra = draft.createFields()
                extra.removeValue(forKey: "name")
                _ = try await session.api.createGroup(name: name, extra: extra)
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
