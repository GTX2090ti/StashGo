import SwiftUI

struct SelectOption: Identifiable, Hashable {
    let id: String
    let name: String

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// 通用多选面板：列表 + 搜索 + 完成。编辑页与批量操作共用。
struct MultiSelectSheet: View {
    let title: String
    let options: [SelectOption]
    let onDone: (Set<String>) -> Void

    @State private var selected: Set<String>
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    init(
        title: String,
        options: [SelectOption],
        selected: Set<String>,
        onDone: @escaping (Set<String>) -> Void
    ) {
        self.title = title
        self.options = options
        self.onDone = onDone
        _selected = State(initialValue: selected)
    }

    private var filtered: [SelectOption] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !term.isEmpty else { return options }
        return options.filter { $0.name.lowercased().contains(term) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { option in
                Button {
                    if selected.contains(option.id) {
                        selected.remove(option.id)
                    } else {
                        selected.insert(option.id)
                    }
                } label: {
                    HStack {
                        Text(option.name)
                            .foregroundStyle(.primary)
                        Spacer()
                        if selected.contains(option.id) {
                            Image(systemName: "checkmark")
                                .accessibilityHidden(true)
                                .foregroundStyle(.tint)
                        }
                    }
                }
                .accessibilityAddTraits(selected.contains(option.id) ? [.isSelected] : [])
            }
            .searchable(text: $query, prompt: "搜索…")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        onDone(selected)
                        dismiss()
                    }
                }
            }
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView("无匹配项", systemImage: "magnifyingglass")
                }
            }
        }
    }
}

/// 通用单选面板：点击即选中并关闭。
struct SingleSelectSheet: View {
    let title: String
    let options: [SelectOption]
    var selectedID: String?
    let onPick: (String) -> Void

    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private var filtered: [SelectOption] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !term.isEmpty else { return options }
        return options.filter { $0.name.lowercased().contains(term) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { option in
                Button {
                    onPick(option.id)
                    dismiss()
                } label: {
                    HStack {
                        Text(option.name)
                            .foregroundStyle(.primary)
                        Spacer()
                        if option.id == selectedID {
                            Image(systemName: "checkmark")
                                .accessibilityHidden(true)
                                .foregroundStyle(.tint)
                        }
                    }
                }
                .accessibilityAddTraits(option.id == selectedID ? [.isSelected] : [])
            }
            .searchable(text: $query, prompt: "搜索…")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView("无匹配项", systemImage: "magnifyingglass")
                }
            }
        }
    }
}
