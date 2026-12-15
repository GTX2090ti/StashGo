import Foundation
import Testing
@testable import StashGo

/// 资料库表单写回语义：新建跳过默认值、编辑只提交差异、清空字段要显式提交。
struct LibraryDraftTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    @Test("演员新建只提交填写过的字段")
    func performerCreateSkipsDefaults() {
        var draft = PerformerDraft()
        draft.name = " Alice "
        draft.favorite = true
        draft.tagIDs = ["t1"]
        draft.rating100 = 80

        let input = draft.input(isNew: true)
        #expect(input["name"] == .string("Alice"))
        #expect(input["favorite"] == .bool(true))
        #expect(input["tag_ids"] == .array([.string("t1")]))
        #expect(input["rating100"] == .int(80))
        #expect(input["details"] == nil)
        #expect(input["height_cm"] == nil)
        #expect(input.count == 4)
    }

    @Test("演员编辑只提交差异，清空字段提交空串 / false")
    func performerEditDiff() throws {
        let performer = try decode(
            Performer.self,
            #"{"id":"p1","name":"Alice","details":"bio","favorite":true}"#
        )
        var draft = PerformerDraft(performer: performer)
        draft.details = ""
        draft.favorite = false

        let input = draft.input(isNew: false)
        #expect(input["details"] == .string(""))
        #expect(input["favorite"] == .bool(false))
        #expect(input["name"] == nil)
        #expect(input.count == 2)
        #expect(!draft.input(isNew: false).isEmpty)
    }

    @Test("演员别名 / URL 按逗号、顿号、换行拆分")
    func performerLines() {
        #expect(PerformerDraft.lines("A, B、C\nD") == ["A", "B", "C", "D"])
        #expect(PerformerDraft.lines("  \n , ") == [])
    }

    @Test("工作室清空上级提交 null，新建时只带非空上级")
    func studioParentDiff() throws {
        let studio = try decode(
            Studio.self,
            #"{"id":"s1","name":"S","parent_studio":{"id":"p1","name":"P"}}"#
        )
        var draft = StudioDraft(studio: studio)
        draft.parentID = ""
        let input = draft.input(isNew: false)
        #expect(input["parent_id"] == .null)
        #expect(input["name"] == nil)

        var fresh = StudioDraft()
        fresh.name = "New"
        fresh.parentID = "p2"
        let created = fresh.input(isNew: true)
        #expect(created["name"] == .string("New"))
        #expect(created["parent_id"] == .string("p2"))
        #expect(created["details"] == nil)
    }

    @Test("集合编辑整份提交，清空工作室用 null")
    func groupUpdateFields() throws {
        let group = try decode(
            SceneGroup.self,
            #"{"id":"g1","name":"G","studio":{"id":"s1","name":"S"},"tags":[{"id":"t1","name":"a"}]}"#
        )
        var draft = GroupDraft(group: group)
        draft.studioID = ""

        let fields = draft.updateFields()
        #expect(fields["name"] == .string("G"))
        #expect(fields["studio_id"] == .null)
        #expect(fields["tag_ids"] == .array([.string("t1")]))
        #expect(fields["urls"] == .array([]))
    }

    @Test("集合新建跳过空字段")
    func groupCreateSkipsEmpty() {
        var draft = GroupDraft()
        draft.name = "合集"
        let fields = draft.createFields()
        #expect(fields.count == 1)
        #expect(fields["name"] == .string("合集"))
    }
}
