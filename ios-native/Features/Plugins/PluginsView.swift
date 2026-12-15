import SwiftUI

/// 插件页：列出 Stash 服务端已安装插件（名称 / 版本 / 启停 / 描述 / 任务与钩子）。
///
/// 只读展示：启停要改服务端 config 并重启，与 Flutter 版一致不在移动端处理。
struct PluginsView: View {
    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @State private var model: PluginsModel?

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("插件")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard model == nil else { return }
            let created = PluginsModel(api: session.api)
            model = created
            await created.load()
        }
    }

    @ViewBuilder
    private func content(_ model: PluginsModel) -> some View {
        Group {
            if model.isLoading, !model.isLoaded {
                StatusView(isLoading: true, message: "")
            } else if !model.errorMessage.isEmpty {
                StatusView(message: model.errorMessage) {
                    Task { await model.load() }
                }
            } else if model.plugins.isEmpty {
                ContentUnavailableView(
                    "未安装插件",
                    systemImage: "puzzlepiece.extension",
                    description: Text("Stash 服务端没有启用任何插件。")
                )
            } else {
                List {
                    ForEach(model.plugins) { plugin in
                        row(plugin)
                    }
                }
                .refreshable { await model.load() }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model.load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(model.isLoading)
                .accessibilityLabel("刷新")
            }
        }
    }

    private func row(_ plugin: StashPlugin) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(plugin.enabled ? Color.green : Color.gray)
                    .frame(width: 8, height: 8)
                Text(plugin.displayName)
                    .font(.body.weight(.semibold))
                Spacer(minLength: 0)
                if !plugin.version.isEmpty {
                    Text("v\(plugin.version)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if !plugin.description.isEmpty {
                Text(plugin.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            HStack(spacing: 6) {
                chip(plugin.enabled ? "已启用" : "已停用", systemImage: "power")
                if !plugin.taskNames.isEmpty {
                    chip(L10n.t("{tasks} 任务", settings.language, ["tasks": plugin.taskNames.count]), systemImage: "checklist")
                }
                if !plugin.hookNames.isEmpty {
                    chip(L10n.t("{hooks} 钩子", settings.language, ["hooks": plugin.hookNames.count]), systemImage: "link")
                }
                if !plugin.settings.isEmpty {
                    chip(L10n.t("{count} 设置", settings.language, ["count": plugin.settings.count]), systemImage: "slider.horizontal.3")
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func chip(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.caption2)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Color(.secondarySystemFill), in: Capsule())
            .foregroundStyle(.secondary)
    }
}
