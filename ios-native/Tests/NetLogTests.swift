import Foundation
import Testing
@testable import StashGo

/// M6 网络日志：环形上限、顺序、清空与导出格式。
@Suite(.serialized)
struct NetLogTests {
    private func append(
        _ log: NetLog,
        level: NetLog.Entry.Level = .info,
        status: Int? = 200,
        ms: Int = 12,
        message: String = "",
        url: String = "http://127.0.0.1:9999/graphql"
    ) async {
        await log.append(
            level: level,
            method: "POST",
            url: url,
            status: status,
            milliseconds: ms,
            message: message
        )
    }

    @Test("快照按时间倒序，超过上限淘汰最旧的")
    func snapshotIsNewestFirstAndBounded() async {
        let log = NetLog(capacity: 3)
        for index in 0..<5 {
            await append(log, message: "第\(index)条")
        }
        let entries = await log.snapshot()
        #expect(entries.count == 3)
        #expect(entries.map(\.message) == ["第4条", "第3条", "第2条"])
    }

    @Test("清空后快照为空")
    func clear() async {
        let log = NetLog()
        await append(log)
        await log.clear()
        let entries = await log.snapshot()
        #expect(entries.isEmpty)
    }

    @Test("导出文本含级别、方法、URL、HTTP 状态与耗时")
    @MainActor
    func exportTextFormat() async {
        let log = NetLog()
        await append(log, level: .error, status: 500, ms: 120, message: "GraphQL 错误")
        await append(log, ms: 0)

        let model = NetLogModel(log: log)
        await model.refresh()
        #expect(model.entries.count == 2)

        let text = model.exportText()
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.count == 2)
        #expect(lines[0].contains("[INFO]"))
        #expect(lines[0].contains("POST http://127.0.0.1:9999/graphql"))
        #expect(lines[0].contains("HTTP 200"))
        #expect(!lines[0].contains("0ms"))
        #expect(lines[1].contains("[ERROR]"))
        #expect(lines[1].contains("HTTP 500"))
        #expect(lines[1].contains("120ms"))
        #expect(lines[1].contains("GraphQL 错误"))
    }
}
