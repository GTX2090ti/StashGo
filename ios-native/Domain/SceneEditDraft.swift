import Foundation

/// 短片编辑草稿：**只提交与原始值不同的字段**。
///
/// 与 Flutter 版的差异（有意修正）：Flutter 的编辑页用「非空才提交」，
/// 因此把标题 / 简介 / 日期清空后保存不会生效；这里改成差异比较，
/// 清空字段会显式提交空串 / 空数组 / `studio_id: null`，服务端真的会变空
/// （FEATURE_MAP「P0 验收」要求）。
struct SceneEditDraft: Sendable, Equatable {
    struct Snapshot: Sendable, Equatable {
        var title: String
        var details: String
        var date: String
        var urls: [String]
        var rating100: Int
        var studioID: String?
        var performerIDs: Set<String>
        var tagIDs: Set<String>
        var groupIDs: Set<String>
    }

    // 可编辑值
    var title: String
    var details: String
    var date: String
    var urlsText: String
    var rating100: Int
    var studioID: String?
    var performerIDs: Set<String>
    var tagIDs: Set<String>
    var groupIDs: Set<String>

    /// 原有集合的 scene_index，写回时保留集合内顺序（没有顺序的集合不在此表里）。
    var groupIndex: [String: Int]

    let original: Snapshot
    /// 集合成员关系没读到时不提交 groups，否则会把已有成员整组覆盖掉。
    let groupsLoaded: Bool

    /// - Parameters:
    ///   - groupIDs: 当前所属集合；`groupsLoaded` 为 false 时不参与写回。
    ///   - groupIndex: 有顺序的集合 id → scene_index，写回时原样保留。
    init(
        scene: Scene,
        groupIDs: Set<String> = [],
        groupIndex: [String: Int] = [:],
        groupsLoaded: Bool = false
    ) {
        title = scene.title
        details = scene.details
        date = scene.date
        urlsText = scene.urls.joined(separator: "\n")
        rating100 = scene.rating100
        studioID = scene.studio?.id
        performerIDs = Set(scene.performers.map(\.id))
        tagIDs = Set(scene.tags.map(\.id))
        self.groupIDs = groupIDs
        self.groupIndex = groupIndex
        self.groupsLoaded = groupsLoaded
        original = Snapshot(
            title: scene.title,
            details: scene.details,
            date: scene.date,
            urls: scene.urls,
            rating100: scene.rating100,
            studioID: scene.studio?.id,
            performerIDs: Set(scene.performers.map(\.id)),
            tagIDs: Set(scene.tags.map(\.id)),
            groupIDs: groupIDs
        )
    }

    /// URL 输入框：每行一个，去空白、去空行。
    var parsedURLs: [String] {
        urlsText
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// 差异字段。键名与 `SceneUpdateInput` 一致，不含 `id`。
    func diff() -> [String: JSONValue] {
        var input: [String: JSONValue] = [:]

        let newTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if newTitle != original.title.trimmingCharacters(in: .whitespacesAndNewlines) {
            input["title"] = .string(newTitle)
        }

        let newDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
        if newDetails != original.details.trimmingCharacters(in: .whitespacesAndNewlines) {
            input["details"] = .string(newDetails)
        }

        let newDate = date.trimmingCharacters(in: .whitespacesAndNewlines)
        if newDate != original.date.trimmingCharacters(in: .whitespacesAndNewlines) {
            input["date"] = .string(newDate)
        }

        if parsedURLs != original.urls {
            input["urls"] = .array(parsedURLs.map { .string($0) })
        }

        if rating100 != original.rating100 {
            input["rating100"] = .int(rating100)
        }

        if studioID != original.studioID {
            // 缺省不传 = 不修改；必须显式 null 才会取消工作室。
            input["studio_id"] = studioID.map { JSONValue.string($0) } ?? .null
        }

        if performerIDs != original.performerIDs {
            input["performer_ids"] = .array(performerIDs.sorted().map { .string($0) })
        }

        if tagIDs != original.tagIDs {
            // 服务端对 tag_ids 是**全量替换**：这里提交的集合就是最终集合。
            input["tag_ids"] = .array(tagIDs.sorted().map { .string($0) })
        }

        if groupsLoaded, groupIDs != original.groupIDs {
            input["groups"] = .array(
                groupIDs.sorted().map { id in
                    var item: [String: JSONValue] = ["group_id": .string(id)]
                    if let index = groupIndex[id] {
                        item["scene_index"] = .int(index)
                    }
                    return .object(item)
                }
            )
        }

        return input
    }

    var hasChanges: Bool { !diff().isEmpty }

    var changedFieldCount: Int { diff().count }
}
