import SwiftUI

/// 网络日志：请求结果环形列表（200 条），支持复制全部与清空。
///
/// 入口在设置 → 排查；与 Flutter 的 `net_log_page.dart` 同字段、同脱敏口径
/// （不记 API Key）。
struct NetLogView: View {
    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @State private var model: NetLogModel?

    private var language: AppLanguage { settings.language }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("\(L10n.t("网络日志", language))（\(model?.entries.count ?? 0)）")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard model == nil else { return }
            let created = NetLogModel(log: session.log)
            model = created
            await created.start()
        }
    }

    @ViewBuilder
    private func content(_ model: NetLogModel) -> some View {
        @Bindable var model = model

        Group {
            if model.entries.isEmpty {
                if !model.isLoaded {
                    StatusView(isLoading: true, message: "")
                } else {
                    ContentUnavailableView(
                        L10n.t("暂无网络日志", language),
                        systemImage: "doc.text.magnifyingglass",
                        description: Text(L10n.t("发出请求后这里会记录状态与耗时。", language))
                    )
                }
            } else {
                List {
                    ForEach(model.entries) { entry in
                        row(entry)
                    }
                }
                .refreshable { await model.refresh() }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    model.copyAll()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .disabled(model.entries.isEmpty)
                .accessibilityLabel(L10n.t("复制全部", language))

                Button(role: .destructive) {
                    Task { await model.clear() }
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(model.entries.isEmpty)
                .accessibilityLabel(L10n.t("清空", language))
            }
        }
        .toast($model.toastMessage, isError: model.toastIsError)
    }

    private func row(_ entry: NetLog.Entry) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(entry.level.rawValue.uppercased())
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(tint(entry.level).opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                    .foregroundStyle(tint(entry.level))
                Text(entry.method)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(Self.time.string(from: entry.date))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                if entry.milliseconds > 0 {
                    Text("\(entry.milliseconds) ms")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            if !entry.message.isEmpty {
                Text(entry.message)
                    .font(.caption)
                    .foregroundStyle(entry.level == .error ? .red : .primary)
                    .lineLimit(3)
            }
            HStack(spacing: 4) {
                Text(entry.url)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let status = entry.status {
                    Text("· HTTP \(status)")
                        .font(.caption2)
                        .foregroundStyle(status >= 400 ? Color.orange : Color.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func tint(_ level: NetLog.Entry.Level) -> Color {
        switch level {
        case .info: return .secondary
        case .warning: return .orange
        case .error: return .red
        }
    }

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}
