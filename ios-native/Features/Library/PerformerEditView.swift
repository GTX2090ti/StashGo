import SwiftUI

/// 演员新建 / 编辑（字段对齐 Stash 0.31.1 的 PerformerCreateInput /
/// PerformerUpdateInput，表单分组与 Flutter 的 `PerformerForm` 一致）。
///
/// 编辑态只提交改动字段；清空字段会显式提交空串 / 空数组，服务端真的会变空。
struct PerformerEditView: View {
    let performerID: String?
    var onChanged: () -> Void = {}

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var draft = PerformerDraft()
    @State private var tagOptions: [Tag] = []
    @State private var isLoading = true
    @State private var isSaving = false
    @State private var errorMessage = ""
    @State private var showTagPicker = false

    private var isNew: Bool { performerID == nil }

    var body: some View {
        Form {
            Section("基本信息") {
                TextField(isNew ? "名称（必填）" : "名称", text: $draft.name)
                TextField("区别名（同名演员的补充说明）", text: $draft.disambiguation)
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
                Picker("性别", selection: $draft.gender) {
                    Text("未设置").tag("")
                    ForEach(PerformerEnums.genders) { option in
                        Text(option.label).tag(option.key)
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

            Section("出生与地区") {
                TextField("出生日期（yyyy-MM-dd）", text: dashedBinding(\.birthdate))
                    .keyboardType(.numbersAndPunctuation)
                TextField("去世日期（yyyy-MM-dd）", text: dashedBinding(\.deathDate))
                    .keyboardType(.numbersAndPunctuation)
                TextField("国籍", text: $draft.country)
                TextField("族裔", text: $draft.ethnicity)
            }

            Section("身体数据") {
                TextField("身高（cm）", text: $draft.heightText)
                    .keyboardType(.numberPad)
                TextField("体重（kg）", text: $draft.weightText)
                    .keyboardType(.numberPad)
                TextField("三围（如 34B-24-35）", text: $draft.measurements)
                TextField("隆胸（如 natural / fake）", text: $draft.fakeTits)
                TextField("阴茎长度（cm）", text: $draft.penisText)
                    .keyboardType(.decimalPad)
                Picker("环切状态", selection: $draft.circumcised) {
                    Text("未设置").tag("")
                    ForEach(PerformerEnums.circumcised) { option in
                        Text(option.label).tag(option.key)
                    }
                }
                TextField("瞳色", text: $draft.eyeColor)
                TextField("发色", text: $draft.hairColor)
            }

            Section("职业生涯") {
                TextField("出道年份（如 2015）", text: $draft.careerStart)
                    .keyboardType(.numbersAndPunctuation)
                TextField("隐退年份（如 2020）", text: $draft.careerEnd)
                    .keyboardType(.numbersAndPunctuation)
                if draft.careerStart.isEmpty, draft.careerEnd.isEmpty,
                   !draft.legacyCareerLength.isEmpty {
                    Text(L10n.t("服务器仅有旧字段：{value}", settings.language, ["value": draft.legacyCareerLength]))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section("纹身与穿孔") {
                TextEditor(text: $draft.tattoos)
                    .frame(minHeight: 60)
                    .font(.footnote)
                TextEditor(text: $draft.piercings)
                    .frame(minHeight: 60)
                    .font(.footnote)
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
        .navigationTitle(isNew ? "添加演员" : "编辑演员")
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

    // MARK: - 标签胶囊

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

    /// 日期输入收敛为 yyyy-MM-dd（与 Flutter 的 `DateDashInputFormatter` 一致）。
    private func dashedBinding(_ keyPath: WritableKeyPath<PerformerDraft, String>) -> Binding<String> {
        Binding(
            get: { draft[keyPath: keyPath] },
            set: { draft[keyPath: keyPath] = Formatters.dashedDate($0) }
        )
    }

    // MARK: - 加载与保存

    private func load() async {
        isLoading = true
        defer { isLoading = false }

        if let id = performerID {
            do {
                guard let performer = try await session.api.performer(id: id) else {
                    errorMessage = "加载失败"
                    return
                }
                draft = PerformerDraft(performer: performer)
            } catch {
                errorMessage = L10n.t("加载失败：{error}", settings.language, ["error": describeError(error)])
                return
            }
        }

        do {
            tagOptions = try await session.filterOptions.load(session.api).tags
        } catch {
            tagOptions = []
        }
    }

    private func save() async {
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            errorMessage = "演员名称不能为空"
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
            if let id = performerID {
                try await session.api.updatePerformer(id: id, fields: fields)
            } else {
                _ = try await session.api.createPerformer(fields: fields)
                // 演员列表变了：筛选面板与合并搜索下次都要重新拉。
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
