import SwiftUI

/// 短片编辑页：标题 / 日期 / 评分 / 工作室 / 演员 / 标签 / 集合 / URL / 简介。
///
/// 与 Flutter 版的**有意差异**：保存时只提交与原始值不同的字段。
/// 清空标题 / 简介 / 日期 / 工作室会真的生效（显式空串 / null），
/// 而不是被「非空才提交」吞掉。
struct SceneEditView: View {
    let sceneID: String
    var onSaved: () -> Void = {}

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var model: SceneEditModel?
    @State private var showStudioPicker = false
    @State private var showPerformerPicker = false
    @State private var showTagPicker = false
    @State private var showGroupPicker = false
    @State private var namePrompt: NamePrompt?
    @State private var nameText = ""

    private enum NamePrompt: String, Identifiable {
        case studio, tag, group

        var id: String { rawValue }

        var title: String {
            switch self {
            case .studio: return "新建工作室"
            case .tag: return "新建标签"
            case .group: return "新建集合"
            }
        }

        var field: String {
            switch self {
            case .studio: return "工作室名称"
            case .tag: return "标签名称"
            case .group: return "集合名称"
            }
        }
    }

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
                let created = SceneEditModel(
                    sceneID: sceneID,
                    api: session.api,
                    filterOptions: session.filterOptions,
                    search: session.search
                )
                model = created
                await created.load()
            }
        }
    }

    @ViewBuilder
    private func content(model: SceneEditModel) -> some View {
        @Bindable var model = model

        Group {
            if model.isLoading, model.draft == nil {
                StatusView(isLoading: true, message: "")
            } else if let draft = model.draft {
                form(draft: draft, model: model)
            } else {
                StatusView(
                    message: model.errorMessage.isEmpty ? "加载失败" : model.errorMessage,
                    onRetry: { Task { await model.load() } }
                )
            }
        }
        .navigationTitle("编辑短片")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    Task {
                        if await model.save() {
                            onSaved()
                            dismiss()
                        }
                    }
                } label: {
                    Text(model.isSaving ? "保存中…" : "保存")
                }
                .disabled(model.isSaving || model.draft == nil)
            }
        }
        .toast($model.toastMessage, isError: model.toastIsError)
        .interactiveDismissDisabled(model.isSaving)
        .sheet(isPresented: $showStudioPicker) {
            SingleSelectSheet(
                title: "选择工作室",
                options: model.options.studios.map { SelectOption(id: $0.id, name: $0.name) },
                selectedID: draftStudioID(model)
            ) { id in
                model.draft?.studioID = id
            }
        }
        .sheet(isPresented: $showPerformerPicker) {
            MultiSelectSheet(
                title: "选择演员",
                options: model.options.performers.map { SelectOption(id: $0.id, name: $0.name) },
                selected: model.draft?.performerIDs ?? []
            ) { picks in
                model.draft?.performerIDs = picks
            }
        }
        .sheet(isPresented: $showTagPicker) {
            MultiSelectSheet(
                title: "选择标签",
                options: model.options.tags.map { SelectOption(id: $0.id, name: $0.name) },
                selected: model.draft?.tagIDs ?? []
            ) { picks in
                model.draft?.tagIDs = picks
            }
        }
        .sheet(isPresented: $showGroupPicker) {
            MultiSelectSheet(
                title: "选择集合",
                options: model.groups.map { SelectOption(id: $0.id, name: $0.name) },
                selected: model.draft?.groupIDs ?? []
            ) { picks in
                guard model.groupsLoaded else {
                    model.showToast("集合信息未加载，本次保存不会修改集合", isError: true)
                    return
                }
                model.draft?.groupIDs = picks
            }
        }
        .alert(
            Text(namePrompt?.title ?? ""),
            isPresented: Binding(
                get: { namePrompt != nil },
                set: { if !$0 { namePrompt = nil } }
            )
        ) {
            TextField(namePrompt?.field ?? "", text: $nameText)
            Button("取消", role: .cancel) {
                namePrompt = nil
                nameText = ""
            }
            Button("创建") {
                let name = nameText
                let prompt = namePrompt
                namePrompt = nil
                nameText = ""
                Task {
                    switch prompt {
                    case .studio: await model.createStudio(named: name)
                    case .tag: await model.createTag(named: name)
                    case .group: await model.createGroup(named: name)
                    case nil: break
                    }
                }
            }
        }
    }

    // MARK: - 表单

    private func form(draft: SceneEditDraft, model: SceneEditModel) -> some View {
        Form {
            Section("基本信息") {
                TextField("标题", text: text(keyPath: \.title, model: model))
                TextField(
                    "日期（yyyy-MM-dd）",
                    text: text(keyPath: \.date, model: model)
                )
                .keyboardType(.numbersAndPunctuation)
                .onChange(of: model.draft?.date ?? "") { _, value in
                    let formatted = Formatters.dashedDate(value)
                    if formatted != value {
                        model.draft?.date = formatted
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("评分")
                        Spacer()
                        Text(
                            draft.rating100 > 0
                                ? Formatters.rating(draft.rating100)
                                : "未评分"
                        )
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(model.draft?.rating100 ?? 0) },
                            set: { model.draft?.rating100 = Int($0.rounded()) }
                        ),
                        in: 0...100,
                        step: 5
                    )
                }
            }

            Section("工作室") {
                Button {
                    showStudioPicker = true
                } label: {
                    HStack {
                        Text(studioLabel(model))
                            .foregroundStyle(draft.studioID == nil ? .secondary : .primary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                Button("新建工作室") {
                    nameText = ""
                    namePrompt = .studio
                }
            }

            Section(header: Text(L10n.t("演员（{count}）", settings.language, ["count": draft.performerIDs.count]))) {
                chipRow(
                    ids: draft.performerIDs,
                    name: { id in
                        model.options.performers.first { $0.id == id }?.name ?? id
                    },
                    onRemove: { model.draft?.performerIDs.remove($0) }
                )
                Button("选择演员") { showPerformerPicker = true }
            }

            Section(header: Text(L10n.t("标签（{count}）", settings.language, ["count": draft.tagIDs.count]))) {
                chipRow(
                    ids: draft.tagIDs,
                    name: { id in model.options.tags.first { $0.id == id }?.name ?? id },
                    onRemove: { model.draft?.tagIDs.remove($0) }
                )
                HStack {
                    Button("选择标签") { showTagPicker = true }
                    Spacer()
                    Button("新建标签") {
                        nameText = ""
                        namePrompt = .tag
                    }
                }
            }

            Section {
                if !model.groupsLoaded {
                    Text("集合信息未加载，本次保存不会修改集合")
                        .font(.footnote)
                        .foregroundStyle(.red)
                } else {
                    chipRow(
                        ids: draft.groupIDs,
                        name: { id in model.groups.first { $0.id == id }?.name ?? id },
                        onRemove: { model.draft?.groupIDs.remove($0) }
                    )
                    HStack {
                        Button("选择集合") { showGroupPicker = true }
                        Spacer()
                        Button("新建集合") {
                            nameText = ""
                            namePrompt = .group
                        }
                    }
                }
            } header: {
                Text(L10n.t("集合（{count}）", settings.language, ["count": draft.groupIDs.count]))
            }

            Section("URL（每行一个）") {
                TextEditor(text: text(keyPath: \.urlsText, model: model))
                    .frame(minHeight: 70)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.footnote.monospaced())
            }

            Section("简介") {
                TextEditor(text: text(keyPath: \.details, model: model))
                    .frame(minHeight: 110)
            }

            if !model.errorMessage.isEmpty {
                Section {
                    Text(model.errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section {
                Text(L10n.t(
                    "本次将提交 {count} 个改动字段；未改动的字段不会发送。",
                    settings.language,
                    ["count": model.changedFieldCount]
                ))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - 辅助

    private func text(
        keyPath: WritableKeyPath<SceneEditDraft, String>,
        model: SceneEditModel
    ) -> Binding<String> {
        Binding(
            get: { model.draft?[keyPath: keyPath] ?? "" },
            set: { model.draft?[keyPath: keyPath] = $0 }
        )
    }

    private func draftStudioID(_ model: SceneEditModel) -> String? {
        model.draft?.studioID
    }

    private func studioLabel(_ model: SceneEditModel) -> String {
        guard let id = model.draft?.studioID else { return "选择工作室" }
        return model.options.studios.first { $0.id == id }?.name ?? "已选工作室"
    }

    @ViewBuilder
    private func chipRow(
        ids: Set<String>,
        name: @escaping (String) -> String,
        onRemove: @escaping (String) -> Void
    ) -> some View {
        if ids.isEmpty {
            Text("未选择")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else {
            FlowLayout(spacing: 6) {
                ForEach(ids.sorted(), id: \.self) { id in
                    HStack(spacing: 5) {
                        Text(name(id))
                            .font(.caption)
                        Button {
                            onRemove(id)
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
}
