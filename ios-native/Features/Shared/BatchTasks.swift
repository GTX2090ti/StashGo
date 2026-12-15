import SwiftUI

/// 顶栏后台任务按钮：有任务时显示进度，没有时只是入口。
struct BatchTaskButton: View {
    let center: BatchTaskCenter
    let action: () -> Void

    /// 正在跑的任务优先，没有则取排队中的第一个。
    private var activeEntry: BatchTaskCenter.Entry? {
        if let running = center.entries.first(where: { $0.status == .running }) {
            return running
        }
        return center.entries.first(where: { $0.isActive })
    }

    var body: some View {
        Button(action: action) {
            if let active = activeEntry {
                HStack(spacing: 5) {
                    ProgressView(value: active.progress)
                        .frame(width: 20)
                    Text("\(active.finished)/\(active.total)")
                        .font(.caption2)
                        .monospacedDigit()
                }
            } else {
                Image(systemName: "tray.full")
            }
        }
        .accessibilityLabel("后台任务")
    }
}

/// 后台任务列表：进度、取消、清理已完成。
struct BatchTasksView: View {
    let center: BatchTaskCenter
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if center.entries.isEmpty {
                    ContentUnavailableView("没有后台任务", systemImage: "tray")
                }
                ForEach(center.entries) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(entry.title)
                                .font(.subheadline)
                            Spacer()
                            Text(entry.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if entry.isActive {
                            ProgressView(value: entry.progress)
                            Button("取消", role: .destructive) {
                                center.cancel(entry.id)
                            }
                            .font(.footnote)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .navigationTitle("后台任务")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("清理已完成") { center.clearFinished() }
                        .disabled(center.entries.allSatisfy(\.isActive))
                }
            }
        }
    }
}
