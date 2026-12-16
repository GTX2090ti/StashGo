import Foundation
import Testing
@testable import StashGo

/// 固定 JSON 解码：字段缺失、类型差异都不能让整页崩（服务端小版本差异是常态）。
@Suite
struct SceneDecodingTests {
    private func decode(_ json: String) throws -> Scene {
        try JSONDecoder().decode(Scene.self, from: Data(json.utf8))
    }

    @Test("卡片字段完整解码，时长取第一个文件")
    func decodesCardFields() throws {
        let scene = try decode(
            #"""
            {
              "id": "42",
              "title": "示例短片",
              "date": "2024-05-01",
              "created_at": "2024-05-02T10:11:12Z",
              "rating100": 80,
              "o_counter": 3,
              "play_count": 7,
              "organized": true,
              "studio": { "id": "s1", "name": "示例工作室" },
              "performers": [ { "id": "p1", "name": "演员甲" }, { "id": "p2", "name": "演员乙" } ],
              "tags": [ { "id": "t1", "name": "标签" } ],
              "paths": { "screenshot": "/shot/42.jpg", "webp": "/shot/42.webp" },
              "files": [ { "height": 1080, "duration": 754.4 } ],
              "captions": [ { "caption_type": "srt" } ]
            }
            """#
        )
        #expect(scene.id == "42")
        #expect(scene.rating100 == 80)
        #expect(scene.oCounter == 3)
        #expect(scene.playCount == 7)
        #expect(scene.organized)
        #expect(scene.studio?.name == "示例工作室")
        #expect(scene.performers.count == 2)
        #expect(scene.duration == 754)
        #expect(scene.durationText == "12:34")
        #expect(scene.resolutionText == "1080P")
        #expect(scene.coverPath == "/shot/42.jpg")
        #expect(scene.hasCaption)
        #expect(scene.artistLine == "示例工作室 · 演员甲 · 演员乙")
    }

    @Test("字段缺失回落默认值，不抛错")
    func toleratesMissingFields() throws {
        let scene = try decode(#"{"id":"1"}"#)
        #expect(scene.id == "1")
        #expect(scene.title.isEmpty)
        #expect(scene.rating100 == 0)
        #expect(scene.files.isEmpty)
        #expect(scene.duration == 0)
        #expect(scene.displayTitle == "（无标题）")
        #expect(!scene.hasCaption)
        #expect(scene.coverPath.isEmpty)
    }

    @Test("无标题时展示占位，有标题时用标题")
    func displayTitle() throws {
        let scene = try decode(#"{"id":"1","title":"标题"}"#)
        #expect(scene.displayTitle == "标题")
    }

    @Test("封面优先 cover_image，否则回退截图")
    func coverFallback() throws {
        let scene = try decode(
            #"{"id":"1","cover_image":"/cover.jpg","paths":{"screenshot":"/shot.jpg"}}"#
        )
        #expect(scene.coverPath == "/cover.jpg")

        let fallback = try decode(#"{"id":"2","paths":{"screenshot":"","webp":"/shot.webp"}}"#)
        #expect(fallback.coverPath == "/shot.webp")
    }

    @Test("文件名去目录去扩展名（兼容 Windows 分隔符）")
    func fileBaseName() throws {
        let unix = try decode(#"{"id":"1","files":[{"path":"/media/a/b/My Movie.mp4"}]}"#)
        #expect(unix.fileBaseName == "My Movie")

        let windows = try decode(#"{"id":"2","files":[{"path":"D:\\media\\clip.mkv"}]}"#)
        #expect(windows.fileBaseName == "clip")

        let noExtension = try decode(#"{"id":"3","files":[{"path":"/media/plain"}]}"#)
        #expect(noExtension.fileBaseName == "plain")

        let empty = try decode(#"{"id":"4"}"#)
        #expect(empty.fileBaseName.isEmpty)
    }

    @Test("分辨率角标阈值与 Flutter 版一致")
    func resolutionText() throws {
        let uhd = try decode(#"{"id":"1","files":[{"height":2160}]}"#)
        let fullHD = try decode(#"{"id":"2","files":[{"height":1080}]}"#)
        let hd = try decode(#"{"id":"3","files":[{"height":720}]}"#)
        let sd = try decode(#"{"id":"4","files":[{"height":480}]}"#)
        #expect(uhd.resolutionText == "4K")
        #expect(fullHD.resolutionText == "1080P")
        #expect(hd.resolutionText == "720P")
        #expect(sd.resolutionText.isEmpty)
    }

    @Test("演员年龄：生日未到减一，只到年份时不做修正")
    func performerAge() {
        #expect(PartialDate.ageText(birth: "1990-05-10", reference: "2024-05-09", language: .zh) == "33 岁")
        #expect(PartialDate.ageText(birth: "1990-05-10", reference: "2024-05-10", language: .zh) == "34 岁")
        #expect(PartialDate.ageText(birth: "1990", reference: "2024", language: .zh) == "34 岁")
        // 打码年份（19XX）无法定位，直接不显示。
        #expect(PartialDate.ageText(birth: "199X", reference: "2024", language: .zh).isEmpty)
    }

    @Test("已故演员的年龄算到去世日期并标注")
    func deceasedAge() {
        let performer = decodePerformer(#"{"id":"p","name":"A","birthdate":"1980-01-01","death_date":"2020-01-01"}"#)
        #expect(performer.localizedAgeText(language: .zh) == "40 岁（去世时）")
        #expect(performer.ageAt(sceneDate: "2010-01-01", language: .zh) == "30 岁")
    }

    private func decodePerformer(_ json: String) -> Performer {
        (try? JSONDecoder().decode(Performer.self, from: Data(json.utf8))) ?? Performer()
    }
}
