import SwiftUI

/// 筛选面板：工作室 / 演员 / 标签多选 + 评分 / O 计数 / 时长 / 分辨率 / 日期范围 +
/// 仅看已收藏 / 仅看有封面。字段与 Flutter 的 `SceneFilterSheet` 一一对应。
struct SceneFilterView: View {
    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    private var language: AppLanguage { settings.language }

    let onApply: (SceneFilter) -> Void

    @State private var filter: SceneFilter
    @State private var options = FilterOptions()
    @State private var isLoading = true
    @State private var errorMessage = ""

    @State private var showStudios = false
    @State private var showPerformers = false
    @State private var showTags = false
    @State private var fromDate = Date()
    @State private var toDate = Date()

    init(initial: SceneFilter, onApply: @escaping (SceneFilter) -> Void) {
        self.onApply = onApply
        _filter = State(initialValue: initial)
        _fromDate = State(initialValue: Self.date(from: initial.dateFrom))
        _toDate = State(initialValue: Self.date(from: initial.dateTo))
    }

    var body: some View {
        NavigationStack {
            Form {
                if !errorMessage.isEmpty {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        Button("重试") { Task { await load() } }
                    }
                }

                Section("分类") {
                    selectionRow(
                        title: "工作室",
                        count: filter.studios.count,
                        isEnabled: !isLoading
                    ) { showStudios = true }
                    selectionRow(
                        title: "演员",
                        count: filter.performers.count,
                        isEnabled: !isLoading
                    ) { showPerformers = true }
                    selectionRow(
                        title: "标签",
                        count: filter.tags.count,
                        isEnabled: !isLoading
                    ) { showTags = true }
                }

                Section("评分 ≥") {
                    HStack(spacing: 4) {
                        ForEach(1...10, id: \.self) { step in
                            Button {
                                filter.rating100 = filter.rating100 == step * 10 ? 0 : step * 10
                            } label: {
                                Image(systemName: filter.rating100 >= step * 10 ? "star.fill" : "star")
                                    .foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.04))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(L10n.t("评分", language)) \(step)")
                            .accessibilityAddTraits(
                                filter.rating100 >= step * 10 ? [.isSelected] : []
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }

                Section("条件") {
                    Picker("O 计数 ≥", selection: $filter.oCounter) {
                        Text("不限").tag(0)
                        ForEach(1...5, id: \.self) { Text("\($0)").tag($0) }
                    }
                    Picker("时长 ≥", selection: $filter.durationSeconds) {
                        Text("不限").tag(0)
                        Text("10 分钟").tag(600)
                        Text("30 分钟").tag(1800)
                        Text("60 分钟").tag(3600)
                        Text("120 分钟").tag(7200)
                    }
                    Picker("分辨率 ≥", selection: $filter.resolution) {
                        Text("不限").tag(0)
                        Text("720p").tag(720)
                        Text("1080p").tag(1080)
                        Text("4K").tag(2160)
                    }
                }

                Section("日期范围") {
                    Toggle("限制起始日期", isOn: Binding(
                        get: { !filter.dateFrom.isEmpty },
                        set: { enabled in
                            filter.dateFrom = enabled ? Self.text(from: fromDate) : ""
                        }
                    ))
                    if !filter.dateFrom.isEmpty {
                        DatePicker("起始", selection: $fromDate, in: ...Date(), displayedComponents: .date)
                            .onChange(of: fromDate) { _, value in
                                filter.dateFrom = Self.text(from: value)
                            }
                    }

                    Toggle("限制结束日期", isOn: Binding(
                        get: { !filter.dateTo.isEmpty },
                        set: { enabled in
                            filter.dateTo = enabled ? Self.text(from: toDate) : ""
                        }
                    ))
                    if !filter.dateTo.isEmpty {
                        DatePicker("结束", selection: $toDate, in: ...Date(), displayedComponents: .date)
                            .onChange(of: toDate) { _, value in
                                filter.dateTo = Self.text(from: value)
                            }
                    }
                }

                Section {
                    Toggle("仅看已收藏", isOn: $filter.organized)
                    Toggle("仅看有封面", isOn: $filter.coversOnly)
                }
            }
            .navigationTitle("筛选")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                    Button("重置") { reset() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用") {
                        onApply(filter)
                        dismiss()
                    }
                }
            }
            .overlay {
                if isLoading {
                    ProgressView()
                }
            }
            .task { await load() }
            .sheet(isPresented: $showStudios) {
                MultiSelectSheet(
                    title: "工作室",
                    options: options.studios.map { SelectOption(id: $0.id, name: $0.name) },
                    selected: Set(filter.studios)
                ) { picks in
                    filter.studios = Array(picks)
                }
            }
            .sheet(isPresented: $showPerformers) {
                MultiSelectSheet(
                    title: "演员",
                    options: options.performers.map { SelectOption(id: $0.id, name: $0.name) },
                    selected: Set(filter.performers)
                ) { picks in
                    filter.performers = Array(picks)
                }
            }
            .sheet(isPresented: $showTags) {
                MultiSelectSheet(
                    title: "标签",
                    options: options.tags.map { SelectOption(id: $0.id, name: $0.name) },
                    selected: Set(filter.tags)
                ) { picks in
                    filter.tags = Array(picks)
                }
            }
        }
    }

    private func selectionRow(
        title: String,
        count: Int,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(.primary)
                Spacer()
                Text(count > 0
                     ? L10n.t("已选 {count} 项", language, ["count": count])
                     : L10n.t("未选", language))
                    .font(.footnote)
                    .foregroundStyle(count > 0 ? Color.accentColor : Color.secondary)
                Image(systemName: "chevron.right")
                    .accessibilityHidden(true)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .disabled(!isEnabled)
    }

    private func reset() {
        filter = SceneFilter()
        fromDate = Date()
        toDate = Date()
    }

    private func load() async {
        isLoading = true
        errorMessage = ""
        defer { isLoading = false }
        do {
            options = try await session.filterOptions.load(session.api)
        } catch {
            errorMessage = L10n.t(
                "加载筛选选项失败：{error}",
                language,
                ["error": SceneListModel.message(for: error)]
            )
        }
    }

    private static func date(from text: String) -> Date {
        guard !text.isEmpty else { return Date() }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.date(from: text) ?? Date()
    }

    private static func text(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }
}
