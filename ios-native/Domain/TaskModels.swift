import Foundation

/// Stash 后台任务（GraphQL `jobQueue` 里的一条 Job）。
///
/// 0.19 起 Stash 才有 Job 队列；更老的版本没有该字段，页面按「无任务系统」处理。
/// 字段全部可选：老版本的 jobQueue 不带 progress / error，子任务也可能只是字符串。
struct Job: Decodable, Sendable, Identifiable, Equatable {
    enum Status: String, Sendable {
        case ready = "READY"
        case running = "RUNNING"
        case finished = "FINISHED"
        case failed = "FAILED"
        case cancelled = "CANCELLED"
    }

    let id: String
    let status: String
    let description: String
    let progress: Double?
    let error: String?
    let subTasks: [String]

    init(
        id: String,
        status: String,
        description: String = "",
        progress: Double? = nil,
        error: String? = nil,
        subTasks: [String] = []
    ) {
        self.id = id
        self.status = status
        self.description = description
        self.progress = progress
        self.error = error
        self.subTasks = subTasks
    }

    private enum CodingKeys: String, CodingKey {
        case id, status, description, progress, error, subTasks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        status = (try? c.decode(String.self, forKey: .status)) ?? ""
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        progress = try? c.decodeIfPresent(Double.self, forKey: .progress)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        subTasks = (try? c.decodeIfPresent([JobSubTask].self, forKey: .subTasks))?
            .map(\.text) ?? []
    }

    // MARK: - 展示

    var statusKind: Status? {
        Status(rawValue: status.uppercased())
    }

    /// 与 Flutter 的 `_statusText` 同一套文案。
    var statusText: String {
        switch statusKind {
        case .ready: return "排队中"
        case .running: return "执行中"
        case .finished: return "已完成"
        case .failed: return "失败"
        case .cancelled: return "已取消"
        case nil: return status
        }
    }

    var isTerminal: Bool {
        switch statusKind {
        case .finished, .failed, .cancelled: return true
        default: return false
        }
    }

    var isFailed: Bool {
        statusKind == .failed || statusKind == .cancelled
    }

    /// 0~1 的进度，用于 ProgressView；服务端给的是 0~100。
    var progressFraction: Double? {
        guard let progress, progress > 0 else { return nil }
        return min(max(progress / 100, 0), 1)
    }

    var displayTitle: String {
        description.isEmpty ? "任务" : description
    }

    /// 副标题：子任务描述用「 / 」串起来（Flutter 的 `_jobSubtitle`），
    /// 没有子任务时退回任务 id。
    var subtitle: String {
        if !subTasks.isEmpty { return subTasks.joined(separator: " / ") }
        return id
    }
}

/// 子任务：0.31 是字符串，个别版本回对象（带 description）。
private struct JobSubTask: Decodable, Sendable {
    let text: String

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let value = try? single.decode(String.self) {
            text = value
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        text = (try? c.decode(String.self, forKey: .description)) ?? ""
    }

    private enum CodingKeys: String, CodingKey { case description }
}

// MARK: - 任务选项

/// 扫描选项。与 Flutter 的 `metadataScan` 一致：只把**开启**的开关写进请求，
/// 避免旧版 schema 缺字段时因「变量未使用 / 字段不存在」报错。
struct ScanOptions: Sendable, Equatable {
    /// 空数组 = 扫描全部文件夹；非空 = 只扫所选路径。
    var paths: [String] = []
    var useFileMetadata = false
    var rescan = false
    var generateCovers = false
    var generatePreviews = false
    var generateImagePreviews = false
    var generatePhashes = false
    var generateSpritePreviews = false
}

/// 生成选项。默认值与 Flutter 的 `stash_tasks_page` 相同（封面 / 视频预览 / 图片预览默认开）。
struct GenerateOptions: Sendable, Equatable {
    var overwrite = false
    var covers = true
    var previews = true
    var imagePreviews = true
    var phashes = false
    var sprites = false
    var heatmaps = false
    var markers = false
    var markerImagePreviews = false
    var markerScreenshots = false
    var transcodes = false
    var imagePhashes = false
    var imageThumbnails = false
    var clipPreviews = false
}

/// 自动打标签：只勾选的类别才下发（0.31+ 传 `["*"]`，旧版传布尔）。
struct AutoTagOptions: Sendable, Equatable {
    var performers = true
    var studios = true
    var tags = true
}

/// 任务页需要的一揽子服务端能力探测结果。
struct TaskCapabilities: Sendable, Equatable {
    var mutations: Set<String> = []
    var scanInputFields: Set<String> = []

    static let unknown = TaskCapabilities()

    /// 从候选名里挑第一个服务端支持的；探测失败（空集合）时用第一个候选。
    func pick(_ candidates: [String]) -> String {
        Self.pick(candidates, fields: mutations)
    }

    /// 服务端是否支持候选名之一（空集合 = 未探测，按支持处理）。
    func canUse(_ candidates: [String]) -> Bool {
        Self.canUse(candidates, fields: mutations)
    }

    /// 是否有 Job 任务系统：探测到 mutation 但完全没有任务类字段，才判定为无。
    var supportsJobs: Bool {
        Self.supportsJobs(fields: mutations)
    }

    static func pick(_ candidates: [String], fields: Set<String>) -> String {
        candidates.first(where: fields.contains) ?? candidates.first ?? ""
    }

    static func canUse(_ candidates: [String], fields: Set<String>) -> Bool {
        fields.isEmpty || candidates.contains(where: fields.contains)
    }

    static func supportsJobs(fields: Set<String>) -> Bool {
        fields.isEmpty
            || fields.contains("metadataGenerate")
            || fields.contains("generate")
            || fields.contains("metadataAutoTag")
            || fields.contains("autoTag")
    }
}
