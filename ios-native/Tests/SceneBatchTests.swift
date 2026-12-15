import Foundation
import Testing
@testable import StashGo

@Suite
struct SceneBatchTests {
    @Test("按 100 个 id 分块，整除与不足都不产生空块")
    func chunking() {
        let ids = (0..<250).map { "\($0)" }
        let chunks = SceneBatch.chunks(ids, size: SceneBatch.chunkSize)
        #expect(chunks.count == 3)
        #expect(chunks[0].count == 100)
        #expect(chunks[1].count == 100)
        #expect(chunks[2].count == 50)

        #expect(SceneBatch.chunks([String](), size: 100).isEmpty)
        #expect(SceneBatch.chunks(["a"], size: 100).count == 1)
    }

    @Test("逐条操作按 4 路并发分组")
    func perIDChunking() {
        let chunks = SceneBatch.chunks(["1", "2", "3", "4", "5"], size: SceneBatch.perIDConcurrency)
        #expect(chunks.count == 2)
        #expect(chunks[0].count == 4)
        #expect(chunks[1].count == 1)
    }

    @Test("批量字段形状与 Flutter 版一致")
    func fieldBuilders() {
        #expect(SceneBatch.favorites(true)["organized"] == .bool(true))
        #expect(SceneBatch.rating(80)["rating100"] == .int(80))
        #expect(SceneBatch.studio("s1")["studio_id"] == .string("s1"))

        #expect(SceneBatch.tags(["t1"], add: true)["tag_ids"] == .object([
            "ids": .array([.string("t1")]),
            "mode": .string("ADD")
        ]))
        #expect(SceneBatch.tags(["t1"], add: false)["tag_ids"] == .object([
            "ids": .array([.string("t1")]),
            "mode": .string("REMOVE")
        ]))
        #expect(SceneBatch.performers(["p1"])["performer_ids"] == .object([
            "ids": .array([.string("p1")]),
            "mode": .string("ADD")
        ]))
        #expect(SceneBatch.groups(["g1"])["group_ids"] == .object([
            "ids": .array([.string("g1")]),
            "mode": .string("ADD")
        ]))
    }

    @Test("工作室 / 演员批量目标会跳过已完成项")
    func targets() throws {
        let scenes = try JSONDecoder().decode(
            [Scene].self,
            from: Data(#"""
            [
              { "id": "1", "studio": { "id": "s1", "name": "已有" } },
              { "id": "2" },
              { "id": "3", "performers": [ { "id": "p1", "name": "甲" } ] }
            ]
            """#.utf8)
        )
        #expect(SceneBatch.targetsMissingStudio(scenes) == ["2", "3"])
        #expect(SceneBatch.targetsMissingPerformers(scenes, performerIDs: ["p1"]) == ["1", "2"])
        #expect(SceneBatch.targetsMissingPerformers(scenes, performerIDs: ["p9"]) == ["1", "2", "3"])
    }
}

@Suite
struct FormattersTests {
    @Test("文件大小与时长格式化")
    func sizeAndDuration() {
        #expect(Formatters.fileSize(0).isEmpty)
        #expect(Formatters.fileSize(900) == "900 B")
        #expect(Formatters.fileSize(2048) == "2 KB")
        #expect(Formatters.fileSize(5 * 1024 * 1024) == "5.0 MB")
        #expect(Formatters.fileSize(3 * 1024 * 1024 * 1024) == "3.00 GB")

        #expect(Formatters.duration(0).isEmpty)
        #expect(Formatters.duration(75) == "1:15")
        #expect(Formatters.duration(3700) == "1:01:40")
    }

    @Test("日期输入自动补连字符")
    func dashedDate() {
        #expect(Formatters.dashedDate("2026") == "2026")
        #expect(Formatters.dashedDate("202610") == "2026-10")
        #expect(Formatters.dashedDate("20261003") == "2026-10-03")
        #expect(Formatters.dashedDate("2026-10-03") == "2026-10-03")
        #expect(Formatters.dashedDate("abcdef").isEmpty)
        #expect(Formatters.dashedDate("202610031234") == "2026-10-03")
    }

    @Test("图片地址：相对路径拼接、异主机改写到基址")
    func imageURLRewrite() {
        #expect(ImageURL.rewrite("/shot.jpg", base: "http://192.168.2.180:9999") == "http://192.168.2.180:9999/shot.jpg")
        #expect(ImageURL.rewrite("shot.jpg", base: "http://nas:9999/stash") == "http://nas:9999/stash/shot.jpg")
        // 异主机时 Flutter 的算法是「基址 + 原路径」，路径里的前缀会保留（两版一致）。
        #expect(
            ImageURL.rewrite("http://old-host:9999/stash/shot.jpg", base: "https://new.example")
                == "https://new.example/stash/shot.jpg"
        )
        #expect(
            ImageURL.rewrite("https://same.example/shot.jpg", base: "https://same.example")
                == "https://same.example/shot.jpg"
        )
        #expect(ImageURL.rewrite("", base: "http://a").isEmpty)
    }
}
