import Foundation

/// 请求日志：环形缓冲，最多保留 200 条，供诊断页与网络日志页查看。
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

    init(capacity: Int = 200) {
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
