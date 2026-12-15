import Foundation

/// Stash 服务端任务：扫描 / 生成 / 清理 / 自动打标签 + 任务队列轮询 + 媒体库路径。
///
/// 这些都是 GraphQL 操作（不是 REST），全部走 `request`：
/// - 开关选项只在开启时下发，mutation 名按 introspection 探测（0.31+ 的
///   `metadataScan` / `metadataGenerate` / `metadataClean` / `metadataAutoTag`）；
/// - 任务队列是查询，只读，超时 15 秒；老版本没有 Job 系统时由调用方隐藏列表。
extension StashAPI {
    // MARK: - 能力探测

    /// 任务页需要的两项探测：Mutation 字段集合 + `ScanMetadataInput` 的可选字段。
    /// 与 Flutter 一样在页面进入时探一次，换档案 / 换服务器自然失效。
    func taskCapabilities() async -> TaskCapabilities {
        let mutations = await mutationFields()
        let scanFields = await inputFields("ScanMetadataInput")
        return TaskCapabilities(mutations: mutations, scanInputFields: scanFields)
    }

    // MARK: - 媒体库路径

    /// 可扫描的媒体库路径。探测链与 Flutter 的 `libraryPaths` 一致：
    /// 0.31+ `configuration.general.stashes` → 0.19~0.30 `libraryFolders`
    /// → 更老 `libraryPath` → 兜底 `findFolders`。全部失败返回空数组。
    func libraryPaths() async -> [String] {
        if let paths = await fetchPaths(
            "query { configuration { general { stashes { path } } } }",
            pick: { $0.configuration?.general?.stashes }
        ) {
            return paths
        }
        if let paths = await fetchPaths(
            "query { configuration { general { libraryFolders { path } } } }",
            pick: { $0.configuration?.general?.libraryFolders }
        ) {
            return paths
        }
        if let payload = await fetchPathPayload(
            "query { configuration { general { libraryPath } } }"
        ), let single = payload.configuration?.general?.libraryPath, !single.isEmpty {
            return [single]
        }
        if let paths = await fetchPaths(
            "query { findFolders { folders { path } } }",
            pick: { $0.findFolders?.folders }
        ) {
            return paths
        }
        return []
    }

    private func fetchPathPayload(_ document: String) async -> LibraryPathPayload? {
        let payload: LibraryPathPayload? = try? await request(document)
        return payload
    }

    private func fetchPaths(
        _ document: String,
        pick: (LibraryPathPayload) -> [PathEntry]?
    ) async -> [String]? {
        guard let payload = await fetchPathPayload(document),
              let entries = pick(payload)
        else { return nil }
        let paths = Set(entries.compactMap(\.path).filter { !$0.isEmpty }).sorted()
        return paths.isEmpty ? nil : paths
    }

    // MARK: - 提交任务

    func metadataScan(_ options: ScanOptions) async throws {
        try await performMutation(Self.scanRequest(options), timeout: 15)
    }

    /// 生成任务。`mutation` 由调用方按能力探测传入（metadataGenerate / generate）。
    func generate(
        _ options: GenerateOptions,
        mutation: String,
        sceneIDs: [String] = []
    ) async throws {
        let call = Self.generateRequest(mutation: mutation, options: options, sceneIDs: sceneIDs)
        try await performMutation(call, timeout: 15)
    }

    /// 给指定短片补封面（只补缺失，不覆盖）。mutation 名自动探测。
    func generateCovers(sceneIDs: [String], overwrite: Bool = false) async throws {
        guard !sceneIDs.isEmpty else { return }
        let fields = await mutationFields()
        let mutation = TaskCapabilities.pick(["metadataGenerate", "generate"], fields: fields)
        var options = GenerateOptions()
        options.covers = true
        options.previews = false
        options.imagePreviews = false
        options.overwrite = overwrite
        try await generate(options, mutation: mutation, sceneIDs: sceneIDs)
    }

    func clean(mutation: String, dryRun: Bool) async throws {
        try await performMutation(Self.cleanRequest(mutation: mutation, dryRun: dryRun), timeout: 15)
    }

    func autoTag(mutation: String, options: AutoTagOptions) async throws {
        try await performMutation(Self.autoTagRequest(mutation: mutation, options: options), timeout: 15)
    }

    /// 变更只关心成败：服务端回 `true` 还是对象都不取字段。
    func performMutation(_ call: GraphQLRequest, timeout: TimeInterval) async throws {
        let payload: EmptyPayload = try await request(
            call.document,
            variables: call.variables,
            timeout: timeout
        )
        _ = payload
    }

    // MARK: - 任务队列

    /// 当前任务队列（任务页用精简字段：id / 状态 / 描述 / 子任务）。
    /// `progress` 是老版本没有的字段：整条查询失败时退回不带进度的选择集，
    /// 否则旧服务器上任务列表会整页报错（Flutter 干脆不查 progress）。
    func jobQueue() async throws -> [Job] {
        do {
            return try await requestJobQueue(
                selection: "id status progress description subTasks"
            )
        } catch {
            return try await requestJobQueue(selection: "id status description subTasks")
        }
    }

    /// 按 id 查任务：队列里查不到即视为已结束（返回 nil）。
    /// 老版本 jobQueue 没有 progress / error 字段，整条查询失败时退回精简字段。
    func findJob(_ id: String) async throws -> Job? {
        guard !id.isEmpty else { return nil }
        var list: [Job]
        do {
            list = try await requestJobQueue(selection: "id status progress description error subTasks")
        } catch {
            list = try await requestJobQueue(selection: "id status description subTasks")
        }
        return list.first { $0.id == id }
    }

    private func requestJobQueue(selection: String) async throws -> [Job] {
        let payload: JobQueuePayload = try await request(
            "query { jobQueue { \(selection) } }",
            timeout: 15
        )
        return payload.jobQueue ?? []
    }

    // MARK: - 请求拼装（纯函数，便于测试）

    static func scanRequest(_ options: ScanOptions) -> GraphQLRequest {
        var variables: [String: JSONValue] = [:]
        var declarations: [String] = []
        var fields: [String] = []

        if !options.paths.isEmpty {
            variables["paths"] = .array(options.paths.map { .string($0) })
            declarations.append("$paths: [String!]")
            fields.append("paths: $paths")
        }
        func addBool(_ name: String, _ value: Bool) {
            guard value else { return }
            variables[name] = .bool(true)
            declarations.append("$\(name): Boolean")
            fields.append("\(name): $\(name)")
        }
        addBool("useFileMetadata", options.useFileMetadata)
        addBool("rescan", options.rescan)
        addBool("scanGenerateCovers", options.generateCovers)
        addBool("scanGeneratePreviews", options.generatePreviews)
        addBool("scanGenerateImagePreviews", options.generateImagePreviews)
        addBool("scanGeneratePhashes", options.generatePhashes)
        addBool("scanGenerateSpritePreviews", options.generateSpritePreviews)

        let head = declarations.isEmpty ? "mutation" : "mutation(\(declarations.joined(separator: ", ")))"
        return GraphQLRequest(
            document: "\(head) { metadataScan(input: { \(fields.joined(separator: ", ")) }) }",
            variables: variables
        )
    }

    static func generateRequest(
        mutation: String,
        options: GenerateOptions,
        sceneIDs: [String] = []
    ) -> GraphQLRequest {
        var variables: [String: JSONValue] = [:]
        var declarations: [String] = []
        var fields: [String] = []

        func addBool(_ name: String, _ value: Bool) {
            guard value else { return }
            variables[name] = .bool(true)
            declarations.append("$\(name): Boolean")
            fields.append("\(name): $\(name)")
        }
        addBool("covers", options.covers)
        addBool("sprites", options.sprites)
        addBool("previews", options.previews)
        addBool("imagePreviews", options.imagePreviews)
        addBool("markers", options.markers)
        addBool("markerImagePreviews", options.markerImagePreviews)
        addBool("markerScreenshots", options.markerScreenshots)
        addBool("transcodes", options.transcodes)
        addBool("phashes", options.phashes)
        addBool("imagePhashes", options.imagePhashes)
        addBool("imageThumbnails", options.imageThumbnails)
        // 0.31+ 的 GenerateMetadataInput 叫 interactiveHeatmapsSpeeds，
        // 旧版 generate 才是 interactiveHeatmaps，按 mutation 名区分。
        addBool(
            mutation == "metadataGenerate" ? "interactiveHeatmapsSpeeds" : "interactiveHeatmaps",
            options.heatmaps
        )
        addBool("clipPreviews", options.clipPreviews)
        addBool("overwrite", options.overwrite)
        if !sceneIDs.isEmpty {
            variables["sceneIDs"] = .array(sceneIDs.map { .string($0) })
            declarations.append("$sceneIDs: [ID!]!")
            fields.append("sceneIDs: $sceneIDs")
        }
        let head = declarations.isEmpty ? "mutation" : "mutation(\(declarations.joined(separator: ", ")))"
        return GraphQLRequest(
            document: "\(head) { \(mutation)(input: { \(fields.joined(separator: ", ")) }) }",
            variables: variables
        )
    }

    /// 清理：`CleanInput.dryRun` 是必填字段（Boolean!）。
    static func cleanRequest(mutation: String, dryRun: Bool) -> GraphQLRequest {
        GraphQLRequest(
            document: "mutation($dryRun: Boolean!) { \(mutation)(input: { dryRun: $dryRun }) }",
            variables: ["dryRun": .bool(dryRun)]
        )
    }

    /// 自动打标签：两版 input 结构不同。
    /// - 0.31+ `AutoTagMetadataInput`：performers/studios/tags 是 `[String!]`，
    ///   传 `["*"]` 表示该类别全部，不传表示跳过；
    /// - 旧版 `AutoTagInput`：对应字段是 Boolean。
    static func autoTagRequest(mutation: String, options: AutoTagOptions) -> GraphQLRequest {
        if mutation == "metadataAutoTag" {
            var input: [String: JSONValue] = [:]
            if options.performers { input["performers"] = .array([.string("*")]) }
            if options.studios { input["studios"] = .array([.string("*")]) }
            if options.tags { input["tags"] = .array([.string("*")]) }
            return GraphQLRequest(
                document: "mutation($input: AutoTagMetadataInput!) { \(mutation)(input: $input) }",
                variables: ["input": .object(input)]
            )
        }
        return GraphQLRequest(
            document: """
                mutation($performers: Boolean, $studios: Boolean, $tags: Boolean) {
                  \(mutation)(input: { performers: $performers, studios: $studios, tags: $tags })
                }
                """,
            variables: [
                "performers": .bool(options.performers),
                "studios": .bool(options.studios),
                "tags": .bool(options.tags)
            ]
        )
    }

    // MARK: - 解码

    /// 变更只关心是否成功；服务端回 `true` / 对象都算成功，这里不取字段。
    struct EmptyPayload: Decodable, Sendable {
        init(from decoder: Decoder) throws {}
    }

    struct PathEntry: Decodable, Sendable {
        let path: String?
    }

    private struct JobQueuePayload: Decodable, Sendable {
        let jobQueue: [Job]?
    }

    struct LibraryPathPayload: Decodable, Sendable {
        struct Configuration: Decodable, Sendable {
            struct General: Decodable, Sendable {
                let stashes: [PathEntry]?
                let libraryFolders: [PathEntry]?
                let libraryPath: String?
            }
            let general: General?
        }
        struct FindFolders: Decodable, Sendable {
            let folders: [PathEntry]?
        }
        let configuration: Configuration?
        let findFolders: FindFolders?
    }
}
