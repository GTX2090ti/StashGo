import Foundation

/// 短片筛选条件，字段与 Flutter 版 `SceneFilterState` 一一对应。
///
/// 输出的是 `SceneFilterType` 的原始 JSON：**键名不能硬编码到别处**——
/// 0.31 的 `SceneFilterType` 没有 `studio_id`，工作室必须用 `studios` + `INCLUDES`，
/// 用错键服务端直接 422（Flutter 版修过的 bug）。
struct SceneFilter: Sendable, Equatable {
    var studios: [String] = []
    var tags: [String] = []
    var performers: [String] = []

    /// 0 = 不限；>0 表示 ≥ 该值（提交时减 1 配合 GREATER_THAN）。
    var rating100: Int = 0
    var oCounter: Int = 0
    /// 秒；0 = 不限。
    var durationSeconds: Int = 0
    /// 0 = 不限；720 / 1080 / 2160。
    var resolution: Int = 0

    /// `YYYY-MM-DD`；空 = 不限。
    var dateFrom: String = ""
    var dateTo: String = ""

    var organized: Bool = false
    var coversOnly: Bool = false

    /// 已激活的条件数量（导航角标）。
    var activeCount: Int {
        var count = 0
        if !studios.isEmpty { count += 1 }
        if !tags.isEmpty { count += 1 }
        if !performers.isEmpty { count += 1 }
        if rating100 > 0 { count += 1 }
        if oCounter > 0 { count += 1 }
        if durationSeconds > 0 { count += 1 }
        if resolution > 0 { count += 1 }
        if !dateFrom.isEmpty || !dateTo.isEmpty { count += 1 }
        if organized { count += 1 }
        if coversOnly { count += 1 }
        return count
    }

    var isEmpty: Bool { activeCount == 0 }

    /// 组装 `SceneFilterType`。只输出非空字段。
    func toJSON() -> [String: JSONValue] {
        var json: [String: JSONValue] = [:]
        if !studios.isEmpty {
            json["studios"] = .object([
                "value": .array(studios.map { .string($0) }),
                "modifier": "INCLUDES",
                "depth": .int(-1)
            ])
        }
        if !tags.isEmpty {
            json["tags"] = .object([
                "value": .array(tags.map { .string($0) }),
                "modifier": "INCLUDES",
                "depth": .int(-1)
            ])
        }
        if !performers.isEmpty {
            json["performers"] = .object([
                "value": .array(performers.map { .string($0) }),
                "modifier": "INCLUDES"
            ])
        }
        if rating100 > 0 {
            json["rating100"] = .object([
                "value": .int(rating100 - 1),
                "modifier": "GREATER_THAN"
            ])
        }
        if oCounter > 0 {
            json["o_counter"] = .object([
                "value": .int(oCounter - 1),
                "modifier": "GREATER_THAN"
            ])
        }
        if durationSeconds > 0 {
            json["duration"] = .object([
                "value": .int(durationSeconds - 1),
                "modifier": "GREATER_THAN"
            ])
        }
        if resolution > 0 {
            json["resolution"] = .object([
                "value": .int(resolution),
                "modifier": "GREATER_THAN"
            ])
        }
        if !dateFrom.isEmpty || !dateTo.isEmpty {
            let values = [dateFrom, dateTo].filter { !$0.isEmpty }
            if values.count == 1 {
                json["date"] = .object([
                    "value": .string(values[0]),
                    "modifier": "GREATER_THAN"
                ])
            } else {
                json["date"] = .object([
                    "value": .array(values.map { .string($0) }),
                    "modifier": "BETWEEN"
                ])
            }
        }
        if organized { json["organized"] = .bool(true) }
        if coversOnly { json["covers_only"] = .bool(true) }
        return json
    }
}

/// 排序项。key 与 Stash `SceneSorter` 对齐（date_added→created_at、file_size→filesize、
/// studio_name→studio），方向单独切换。
struct SceneSortOption: Identifiable, Sendable, Equatable {
    let key: String
    let label: String

    var id: String { key }

    static let all: [SceneSortOption] = [
        SceneSortOption(key: "date", label: "发行日期"),
        SceneSortOption(key: "created_at", label: "添加时间"),
        SceneSortOption(key: "title", label: "标题"),
        SceneSortOption(key: "rating", label: "评分"),
        SceneSortOption(key: "play_count", label: "播放次数"),
        SceneSortOption(key: "o_counter", label: "O 计数"),
        SceneSortOption(key: "duration", label: "时长"),
        SceneSortOption(key: "filesize", label: "文件大小"),
        SceneSortOption(key: "performer_count", label: "演员数"),
        SceneSortOption(key: "studio", label: "工作室"),
        SceneSortOption(key: "tag_count", label: "标签数")
    ]

    static func label(for key: String) -> String {
        all.first { $0.key == key }?.label ?? key
    }
}
