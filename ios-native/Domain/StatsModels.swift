import Foundation

/// 媒体库统计（`query { stats { … } }`）。
///
/// 全部字段可选：新版有 `group_count`，旧版只有 `movie_count`；取不到就显示「—」，
/// 与 Flutter 的 `stats_page` 同口径（分组数按 `group_count ?? movie_count ?? 0`）。
struct LibraryStats: Decodable, Sendable, Equatable {
    var sceneCount: Int?
    var scenesSize: Double?
    var scenesDuration: Double?
    var imageCount: Int?
    var imagesSize: Double?
    var galleryCount: Int?
    var performerCount: Int?
    var studioCount: Int?
    var groupCount: Int?
    var movieCount: Int?
    var tagCount: Int?
    var totalOCount: Int?
    var totalPlayDuration: Double?
    var totalPlayCount: Int?
    var scenesPlayed: Int?

    /// 新版分组数，旧版回退 `movie_count`。
    var groups: Int { groupCount ?? movieCount ?? 0 }

    private enum CodingKeys: String, CodingKey {
        case sceneCount = "scene_count"
        case scenesSize = "scenes_size"
        case scenesDuration = "scenes_duration"
        case imageCount = "image_count"
        case imagesSize = "images_size"
        case galleryCount = "gallery_count"
        case performerCount = "performer_count"
        case studioCount = "studio_count"
        case groupCount = "group_count"
        case movieCount = "movie_count"
        case tagCount = "tag_count"
        case totalOCount = "total_o_count"
        case totalPlayDuration = "total_play_duration"
        case totalPlayCount = "total_play_count"
        case scenesPlayed = "scenes_played"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        func int(_ key: CodingKeys) -> Int? {
            if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return value }
            if let value = try? c.decodeIfPresent(Double.self, forKey: key) { return Int(value) }
            return nil
        }
        func double(_ key: CodingKeys) -> Double? {
            if let value = try? c.decodeIfPresent(Double.self, forKey: key) { return value }
            if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return Double(value) }
            return nil
        }

        sceneCount = int(.sceneCount)
        scenesSize = double(.scenesSize)
        scenesDuration = double(.scenesDuration)
        imageCount = int(.imageCount)
        imagesSize = double(.imagesSize)
        galleryCount = int(.galleryCount)
        performerCount = int(.performerCount)
        studioCount = int(.studioCount)
        groupCount = int(.groupCount)
        movieCount = int(.movieCount)
        tagCount = int(.tagCount)
        totalOCount = int(.totalOCount)
        totalPlayDuration = double(.totalPlayDuration)
        totalPlayCount = int(.totalPlayCount)
        scenesPlayed = int(.scenesPlayed)
    }

    init() {}
}

/// 统计卡片的值格式化：数字原样、体积 B/KB/MB/GB/TB、时长按时 / 分 / 秒。
enum StatsFormat {
    static func number(_ value: Int?) -> String {
        guard let value else { return "—" }
        return String(value)
    }

    /// 体积：≥ 100 不保留小数，否则 1 位；非正数固定 `0 B`（与 Flutter 一致）。
    static func size(_ bytes: Double?) -> String {
        guard let bytes else { return "—" }
        if bytes <= 0 { return "0 B" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = bytes
        var unit = 0
        while value >= 1024, unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        let format = value >= 100 ? "%.0f %@" : "%.1f %@"
        return String(format: format, value, units[unit])
    }

    static func duration(_ seconds: Double?, language: AppLanguage) -> String {
        guard let seconds, seconds > 0 else { return "—" }
        var remaining = Int(seconds.rounded())
        let hours = remaining / 3600
        remaining %= 3600
        let minutes = remaining / 60
        let secs = remaining % 60
        if hours > 0 {
            return L10n.t("{h} 小时 {m} 分", language, ["h": hours, "m": minutes])
        }
        if minutes > 0 {
            return L10n.t("{m} 分 {ss} 秒", language, ["m": minutes, "ss": secs])
        }
        return L10n.t("{ss} 秒", language, ["ss": secs])
    }
}
