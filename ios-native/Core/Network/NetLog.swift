import Foundation

/// 请求日志：环形缓冲，最多保留 500 条，供诊断页与网络日志页查看。
/// 只记方法、路径、耗时、状态与错误摘要，**不记 API Key**。
actor NetLog {
    struct Entry: Identifiable, Sendable {
        enum Level: String, Sendable { case info, warning, error }

        let id = UUID()
        let date: Date
        let level: Level
        let method: String
        let url: String
        let status: Int?
        let milliseconds: Int
        let message: String
    }

    private var entries: [Entry] = []
    private let capacity: Int

    /// 500 条上限与 Flutter 版 `NetLog.maxEntries` 对齐（每次请求一到两条，
    /// 够看一整轮问题排查，内存可忽略）。
    init(capacity: Int = 500) {
        self.capacity = capacity
    }

    func append(
        level: Entry.Level,
        method: String,
        url: String,
        status: Int?,
        milliseconds: Int,
        message: String = ""
    ) {
        entries.append(
            Entry(
                date: .now,
                level: level,
                method: method,
                url: url,
                status: status,
                milliseconds: milliseconds,
                message: message
            )
        )
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }
    }

    func snapshot() -> [Entry] {
        entries.reversed()
    }

    func clear() {
        entries.removeAll()
    }
}
