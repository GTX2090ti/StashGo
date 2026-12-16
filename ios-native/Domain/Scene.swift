import Foundation

/// 短片（Stash `Scene`）。
///
/// 解码原则与 FEATURE_MAP 一致：**服务端字段一律可选**，缺字段回落到默认值，
/// 不让一个版本差异把整页解码搞崩（Flutter 版靠 introspection 裁剪 + 动态 Map 兜底）。
struct Scene: Identifiable, Decodable, Sendable, Equatable {
    var id: String = ""
    var title: String = ""
    var details: String = ""
    var date: String = ""
    var createdAt: String = ""
    var rating100: Int = 0
    var oCounter: Int = 0
    var playCount: Int = 0
    /// 秒。取自第一个文件的 `duration`（同一文件组时长一致），与 Flutter 版一致。
    var duration: Int = 0
    var organized: Bool = false
    var urls: [String] = []
    var studio: Studio?
    var performers: [Performer] = []
    var tags: [Tag] = []
    var paths: ScenePaths = ScenePaths()
    var files: [SceneFile] = []
    /// 外挂字幕类型（`caption_type`），列表只用「有没有」。
    var captions: [String] = []
    /// 手动设置的封面；当前查询不取该字段（与 Flutter 版一致，恒为空）。
    var cover: String = ""
    /// 所属集合；只有 `sceneGroups` 查询会回填。
    var groups: [SceneGroupMembership] = []

    init() {}

    private enum CodingKeys: String, CodingKey {
        case id, title, details, date, rating100
        case oCounter = "o_counter"
        case playCount = "play_count"
        case createdAt = "created_at"
        case duration, organized, urls, studio, performers, tags, paths, files, captions
        case cover = "cover_image"
        case groups
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        title = c.string(.title)
        details = c.string(.details)
        date = c.string(.date)
        createdAt = c.string(.createdAt)
        rating100 = c.int(.rating100)
        oCounter = c.int(.oCounter)
        playCount = c.int(.playCount)
        organized = c.bool(.organized)
        urls = c.strings(.urls)
        studio = c.object(.studio)
        performers = c.objects(.performers)
        tags = c.objects(.tags)
        paths = c.object(.paths) ?? ScenePaths()
        files = c.objects(.files)
        let captionEntries: [SceneCaption] = c.objects(.captions)
        captions = captionEntries.map(\.captionType).filter { !$0.isEmpty }
        cover = c.string(.cover)
        groups = c.objects(.groups)
        // 与 Flutter 一致：时长优先取第一个文件，避免顶层 duration 缺失。
        duration = files.first.map { Int($0.duration) } ?? c.int(.duration)
    }

    // MARK: - 展示派生

    var displayTitle: String { title.isEmpty ? "（无标题）" : title }

    /// 第一个文件的主文件名（去目录、去扩展名）。清除削刮后用它回填标题。
    var fileBaseName: String {
        guard let path = files.first?.path, !path.isEmpty else { return "" }
        let name = path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? path
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return name }
        return String(name[name.startIndex..<dot])
    }

    /// 优先用户设置的封面，否则回退视频截图。
    var coverPath: String { cover.isEmpty ? paths.raw : cover }

    var durationText: String {
        guard duration > 0 else { return "" }
        let h = duration / 3600
        let m = (duration % 3600) / 60
        let s = duration % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }

    /// 卡片右上角分辨率角标（与 Flutter 的 `_resText` 同阈值）。
    var resolutionText: String {
        guard let height = files.first?.height else { return "" }
        if height >= 2000 { return "4K" }
        if height >= 1000 { return "1080P" }
        if height >= 700 { return "720P" }
        return ""
    }

    /// 列表副标题：工作室 · 演员，与 Flutter 的拼接方式一致。
    var artistLine: String {
        var parts: [String] = []
        if let studio, !studio.name.isEmpty { parts.append(studio.name) }
        parts.append(contentsOf: performers.map(\.name).filter { !$0.isEmpty })
        return parts.joined(separator: " · ")
    }

    var hasCaption: Bool { !captions.isEmpty }

    /// 写回后局部更新用（避免为一次收藏重新拉整页）。
    func applying(organized: Bool? = nil, playCount: Int? = nil) -> Scene {
        var copy = self
        if let organized { copy.organized = organized }
        if let playCount { copy.playCount = playCount }
        return copy
    }
}

/// 视频截图路径。
struct ScenePaths: Decodable, Sendable, Equatable {
    var screenshot: String = ""
    var webp: String = ""
    var stream: String = ""

    init() {}

    private enum CodingKeys: String, CodingKey { case screenshot, webp, stream }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        screenshot = c.string(.screenshot)
        webp = c.string(.webp)
        stream = c.string(.stream)
    }

    /// 优先 png 截图，回退 webp。
    var raw: String { screenshot.isEmpty ? webp : screenshot }
}

struct SceneFile: Identifiable, Decodable, Sendable, Equatable {
    var id: String = ""
    var path: String = ""
    var height: Int = 0
    var width: Int = 0
    var size: Int = 0
    var modTime: String = ""
    var createdAt: String = ""
    var duration: Double = 0

    init() {}

    private enum CodingKeys: String, CodingKey {
        case id, path, height, width, size, duration
        case modTime = "mod_time"
        case createdAt = "created_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        path = c.string(.path)
        height = c.int(.height)
        width = c.int(.width)
        size = c.int(.size)
        modTime = c.string(.modTime)
        createdAt = c.string(.createdAt)
        duration = c.double(.duration)
    }
}

/// 短片所属集合的成员关系。集合成员存在短片一侧，写回时必须整体带上，
/// 否则服务端会把它当成「清空集合」。
struct SceneGroupMembership: Decodable, Sendable, Equatable, Hashable {
    struct GroupRef: Decodable, Sendable, Equatable, Hashable {
        var id: String = ""

        init() {}

        private enum CodingKeys: String, CodingKey { case id }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.string(.id)
        }
    }

    var sceneIndex: Int?
    var group: GroupRef?

    var groupID: String { group?.id ?? "" }

    private enum CodingKeys: String, CodingKey {
        case sceneIndex = "scene_index"
        case group
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sceneIndex = try? c.decodeIfPresent(Int.self, forKey: .sceneIndex)
        group = c.object(.group)
    }
}

/// 编辑页用的集合成员关系：`sceneGroups` 查询的结果展开成可比较的值。
struct SceneGroupLink: Sendable, Equatable {
    var groupID: String
    var sceneIndex: Int?
}

struct SceneCaption: Decodable, Sendable {
    var captionType: String = ""
    var languageCode: String = ""

    private enum CodingKeys: String, CodingKey {
        case captionType = "caption_type"
        case languageCode = "language_code"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        captionType = c.string(.captionType)
        languageCode = c.string(.languageCode)
    }
}

// MARK: - 容错解码

extension KeyedDecodingContainer {
    /// 字段缺失 / 类型不符都回落到默认值：Stash 小版本差异不该让整页白屏。
    func string(_ key: Key) -> String {
        (try? decodeIfPresent(String.self, forKey: key)) ?? ""
    }

    func int(_ key: Key) -> Int {
        if let value = try? decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? decodeIfPresent(Double.self, forKey: key) { return Int(value) }
        return 0
    }

    func double(_ key: Key) -> Double {
        if let value = try? decodeIfPresent(Double.self, forKey: key) { return value }
        if let value = try? decodeIfPresent(Int.self, forKey: key) { return Double(value) }
        return 0
    }

    func bool(_ key: Key) -> Bool {
        (try? decodeIfPresent(Bool.self, forKey: key)) ?? false
    }

    func strings(_ key: Key) -> [String] {
        let values = (try? decodeIfPresent([String].self, forKey: key)) ?? []
        return values.filter { !$0.isEmpty }
    }

    func objects<T: Decodable>(_ key: Key) -> [T] {
        (try? decodeIfPresent([T].self, forKey: key)) ?? []
    }

    func object<T: Decodable>(_ key: Key) -> T? {
        (try? decodeIfPresent(T.self, forKey: key)) ?? nil
    }
}
