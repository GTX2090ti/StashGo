import Foundation
import Testing
@testable import StashGo

@Suite
struct SceneFilterTests {
    @Test("空筛选不输出任何字段")
    func emptyFilter() {
        let filter = SceneFilter()
        #expect(filter.isEmpty)
        #expect(filter.activeCount == 0)
        #expect(filter.toJSON().isEmpty)
    }

    @Test("工作室 / 标签带 depth -1，演员不带")
    func multiCriterionShape() {
        var filter = SceneFilter()
        filter.studios = ["s1"]
        filter.tags = ["t1"]
        filter.performers = ["p1"]
        let json = filter.toJSON()

        #expect(json["studios"] == .object([
            "value": .array([.string("s1")]),
            "modifier": "INCLUDES",
            "depth": .int(-1)
        ]))
        #expect(json["tags"] == .object([
            "value": .array([.string("t1")]),
            "modifier": "INCLUDES",
            "depth": .int(-1)
        ]))
        #expect(json["performers"] == .object([
            "value": .array([.string("p1")]),
            "modifier": "INCLUDES"
        ]))
    }

    @Test("数值条件提交 value-1 + GREATER_THAN")
    func numericThresholds() {
        var filter = SceneFilter()
        filter.rating100 = 80
        filter.oCounter = 3
        filter.durationSeconds = 600
        filter.resolution = 1080
        let json = filter.toJSON()

        #expect(json["rating100"] == .object(["value": .int(79), "modifier": "GREATER_THAN"]))
        #expect(json["o_counter"] == .object(["value": .int(2), "modifier": "GREATER_THAN"]))
        #expect(json["duration"] == .object(["value": .int(599), "modifier": "GREATER_THAN"]))
        // 分辨率是包含阈值的语义，不减一。
        #expect(json["resolution"] == .object(["value": .int(1080), "modifier": "GREATER_THAN"]))
    }

    @Test("单个日期用 GREATER_THAN，两个日期用 BETWEEN")
    func dateRange() {
        var single = SceneFilter()
        single.dateFrom = "2024-01-01"
        #expect(single.toJSON()["date"] == .object([
            "value": .string("2024-01-01"),
            "modifier": "GREATER_THAN"
        ]))

        var range = SceneFilter()
        range.dateFrom = "2024-01-01"
        range.dateTo = "2024-12-31"
        #expect(range.toJSON()["date"] == .object([
            "value": .array([.string("2024-01-01"), .string("2024-12-31")]),
            "modifier": "BETWEEN"
        ]))
    }

    @Test("开关条件与激活数量")
    func togglesAndCount() {
        var filter = SceneFilter()
        filter.organized = true
        filter.coversOnly = true
        filter.studios = ["s1"]
        filter.rating100 = 40
        #expect(filter.activeCount == 4)
        #expect(!filter.isEmpty)
        #expect(filter.toJSON()["organized"] == .bool(true))
        #expect(filter.toJSON()["covers_only"] == .bool(true))
    }
}

@Suite
struct SceneSearchSortTests {
    private func scenes() throws -> [Scene] {
        try JSONDecoder().decode([Scene].self, from: Data(#"""
            [
              { "id": "1", "date": "2024-01-01" },
              { "id": "2", "date": "" },
              { "id": "3", "date": "2025-01-01" }
            ]
            """#.utf8))
    }

    @Test("空日期永远排最后，方向只影响非空值")
    func emptyDateAlwaysLast() throws {
        var descending = try scenes()
        SceneSearch.sortScenes(&descending, sort: "date", direction: "DESC")
        #expect(descending.map(\.id) == ["3", "1", "2"])

        var ascending = try scenes()
        SceneSearch.sortScenes(&ascending, sort: "date", direction: "ASC")
        #expect(ascending.map(\.id) == ["1", "3", "2"])
    }

    @Test("标题排序忽略大小写")
    func titleSortIgnoringCase() throws {
        var list = try JSONDecoder().decode([Scene].self, from: Data(#"""
            [ { "id": "a", "title": "beta" }, { "id": "b", "title": "Alpha" } ]
            """#.utf8))
        SceneSearch.sortScenes(&list, sort: "title", direction: "ASC")
        #expect(list.map(\.id) == ["b", "a"])
    }
}

@Suite
struct SceneEditDraftTests {
    private func scene(_ json: String) throws -> Scene {
        try JSONDecoder().decode(Scene.self, from: Data(json.utf8))
    }

    private let baseJSON = #"""
        {
          "id": "1",
          "title": "原标题",
          "details": "原简介",
          "date": "2024-05-01",
          "rating100": 60,
          "urls": ["https://a.example"],
          "studio": { "id": "s1", "name": "工作室" },
          "performers": [ { "id": "p1", "name": "甲" } ],
          "tags": [ { "id": "t1", "name": "标签一" }, { "id": "t2", "name": "标签二" } ]
        }
        """#

    @Test("未改动时不提交任何字段")
    func unchangedProducesNoDiff() throws {
        let draft = SceneEditDraft(scene: try scene(baseJSON))
        #expect(draft.diff().isEmpty)
        #expect(!draft.hasChanges)
    }

    @Test("清空标题 / 简介 / 日期会显式提交空串")
    func clearingTextFields() throws {
        var draft = SceneEditDraft(scene: try scene(baseJSON))
        draft.title = "  "
        draft.details = ""
        draft.date = ""
        let diff = draft.diff()
        #expect(diff["title"] == .string(""))
        #expect(diff["details"] == .string(""))
        #expect(diff["date"] == .string(""))
        #expect(diff.count == 3)
    }

    @Test("取消工作室提交 null，改工作室提交 id")
    func studioDiff() throws {
        var cleared = SceneEditDraft(scene: try scene(baseJSON))
        cleared.studioID = nil
        #expect(cleared.diff()["studio_id"] == .null)

        var changed = SceneEditDraft(scene: try scene(baseJSON))
        changed.studioID = "s2"
        #expect(changed.diff()["studio_id"] == .string("s2"))
    }

    @Test("评分改为 0 会提交清除")
    func ratingDiff() throws {
        var draft = SceneEditDraft(scene: try scene(baseJSON))
        draft.rating100 = 0
        #expect(draft.diff()["rating100"] == .int(0))
    }

    @Test("标签全量替换，按 id 排序")
    func tagDiffIsSortedFullReplacement() throws {
        var draft = SceneEditDraft(scene: try scene(baseJSON))
        draft.tagIDs = ["t9", "t3"]
        #expect(draft.diff()["tag_ids"] == .array([.string("t3"), .string("t9")]))
    }

    @Test("演员清空提交空数组")
    func performerCleared() throws {
        var draft = SceneEditDraft(scene: try scene(baseJSON))
        draft.performerIDs = []
        #expect(draft.diff()["performer_ids"] == .array([]))
    }

    @Test("URL 按行拆分、去空白空行")
    func urlsParsing() throws {
        var draft = SceneEditDraft(scene: try scene(baseJSON))
        draft.urlsText = " https://b.example \n\n  https://c.example  \n"
        #expect(draft.diff()["urls"] == .array([
            .string("https://b.example"),
            .string("https://c.example")
        ]))
    }

    @Test("集合未加载时不提交 groups；加载后带 scene_index")
    func groupsSubmission() throws {
        let scene = try scene(baseJSON)

        var notLoaded = SceneEditDraft(scene: scene, groupIDs: ["g1"], groupsLoaded: false)
        notLoaded.groupIDs.insert("g2")
        #expect(notLoaded.diff()["groups"] == nil)

        var loaded = SceneEditDraft(
            scene: scene,
            groupIDs: ["g1"],
            groupIndex: ["g1": 2],
            groupsLoaded: true
        )
        loaded.groupIDs.insert("g2")
        #expect(loaded.diff()["groups"] == .array([
            .object(["group_id": .string("g1"), "scene_index": .int(2)]),
            .object(["group_id": .string("g2")])
        ]))
    }

    @Test("集合成员不变时即使有 index 也不提交")
    func unchangedGroups() throws {
        let draft = SceneEditDraft(
            scene: try scene(baseJSON),
            groupIDs: ["g1"],
            groupIndex: ["g1": 4],
            groupsLoaded: true
        )
        #expect(draft.diff()["groups"] == nil)
    }
}
