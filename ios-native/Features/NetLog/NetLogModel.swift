import Foundation
import Observation
import UIKit

/// 网络日志页状态：轮询 `NetLog` 环形缓冲，支持导出与清空。
///
/// `NetLog` 是 actor（请求从后台线程写），这里按 1.5 秒轮询快照，
/// 效果等同 Flutter 里对 `ChangeNotifier` 的监听，且不用把日志搬到主线程。
@MainActor
@Observable
final class NetLogModel {
    private(set) var entries: [NetLog.Entry] = []
    private(set) var isLoaded = false

    var toastMessage: String?
    var toastIsError = false

    private let log: NetLog

    init(log: NetLog) {
        self.log = log
    }

    func start() async {
        await refresh()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1.5))
            if Task.isCancelled { return }
            let latest = await log.snapshot()
            if latest.count != entries.count || latest.first?.id != entries.first?.id {
                entries = latest
            }
        }
    }

    func refresh() async {
        entries = await log.snapshot()
        isLoaded = true
    }

    func clear() async {
        await log.clear()
        await refresh()
    }

    /// 导出文本：`时间 [级别] 方法 URL · HTTP 状态 · 耗时 · 消息`。
    /// 已脱敏——`NetLog` 本身不记 API Key。
    func exportText() -> String {
        entries.map { entry in
            var line = "\(Self.timestamp.string(from: entry.date)) "
            line += "[\(entry.level.rawValue.uppercased())] "
            line += "\(entry.method) \(entry.url)"
            if let status = entry.status {
                line += " · HTTP \(status)"
            }
            if entry.milliseconds > 0 {
                line += " · \(entry.milliseconds)ms"
            }
            if !entry.message.isEmpty {
                line += " · \(entry.message)"
            }
            return line
        }
        .joined(separator: "\n")
    }

    func copyAll() {
        let text = exportText()
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        showToast("日志已复制")
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
    }

    private static let timestamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()
}
