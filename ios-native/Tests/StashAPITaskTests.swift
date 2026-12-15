import Foundation
import Testing
@testable import StashGo

/// 从请求体里取 GraphQL 查询文本与变量。
private func taskQueryText(_ body: String) -> String {
    guard let data = body.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let query = json["query"] as? String
    else { return "" }
    return query
}

private func taskVariables(_ body: String) -> [String: Any] {
    guard let data = body.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let variables = json["variables"] as? [String: Any]
    else { return [:] }
    return variables
}

/// M5 数据层：任务（扫描 / 生成 / 清理 / 打标签）、任务队列、插件、削刮器包。
@Suite(.serialized)
struct StashAPITaskTests {
    private func makeAPI() -> StashAPI {
        let profile = ServerProfile(
            name: "测试",
            lanURL: "http://127.0.0.1:9999",
            wanURL: ""
        )
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TaskStubURLProtocol.self]
        return StashAPI(
            profile: profile,
            apiKey: "test-key",
            transport: GraphQLTransport(session: URLSession(configuration: configuration)),
            log: NetLog()
        )
    }

    // MARK: - 能力探测

    @Test("能力探测：候选名优先用服务端支持的那个，空集合按支持处理")
    func capabilityPicking() {
        #expect(TaskCapabilities.pick(["metadataGenerate", "generate"], fields: ["generate"]) == "generate")
        #expect(TaskCapabilities.pick(["metadataGenerate", "generate"], fields: []) == "metadataGenerate")
        #expect(TaskCapabilities.canUse(["metadataClean", "clean"], fields: ["clean"]))
        #expect(TaskCapabilities.supportsJobs(fields: ["sceneUpdate"]) == false)
        #expect(TaskCapabilities.supportsJobs(fields: []) == true)
        #expect(TaskCapabilities.supportsJobs(fields: ["metadataAutoTag"]))
    }

    // MARK: - 请求拼装

    @Test("扫描只下发开启的开关，全关时不带任何变量")
    func scanRequestOnlyEnabledOptions() {
        var options = ScanOptions()
        options.rescan = true
        options.generateCovers = true
        let call = StashAPI.scanRequest(options)

        #expect(call.document.hasPrefix("mutation($rescan: Boolean, $scanGenerateCovers: Boolean)"))
        #expect(call.document.contains("metadataScan(input: { rescan: $rescan, scanGenerateCovers: $scanGenerateCovers })"))
        #expect(!call.document.contains("useFileMetadata"))
        #expect(!call.document.contains("paths"))
        #expect(call.variables == ["rescan": .bool(true), "scanGenerateCovers": .bool(true)])

        let empty = StashAPI.scanRequest(ScanOptions())
        #expect(empty.document.hasPrefix("mutation { metadataScan"))
        #expect(empty.variables.isEmpty)
    }

    @Test("扫描范围非空时下发 paths 变量")
    func scanRequestWithPaths() {
        var options = ScanOptions()
        options.paths = ["/data/PT", "/data/Set"]
        let call = StashAPI.scanRequest(options)

        #expect(call.document.contains("$paths: [String!]"))
        #expect(call.variables["paths"] == .array([.string("/data/PT"), .string("/data/Set")]))
    }

    @Test("生成的交互热图字段名随 mutation 变化，sceneIDs 只在非空时下发")
    func generateRequestHeatmapName() {
        var options = GenerateOptions()
        options.heatmaps = true

        let modern = StashAPI.generateRequest(
            mutation: "metadataGenerate",
            options: options,
            sceneIDs: ["s1"]
        )
        #expect(modern.document.contains("interactiveHeatmapsSpeeds: $interactiveHeatmapsSpeeds"))
        #expect(!modern.document.contains("$interactiveHeatmaps:"))
        #expect(modern.variables["sceneIDs"] == .array([.string("s1")]))
        #expect(modern.document.contains("$sceneIDs: [ID!]!"))

        let legacy = StashAPI.generateRequest(mutation: "generate", options: options)
        #expect(legacy.document.contains("interactiveHeatmaps: $interactiveHeatmaps"))
        #expect(legacy.document.contains("generate(input:"))
        #expect(legacy.variables["sceneIDs"] == nil)
    }

    @Test("清理固定带 dryRun，默认只预览")
    func cleanRequest() {
        let call = StashAPI.cleanRequest(mutation: "metadataClean", dryRun: true)
        #expect(call.document.contains("metadataClean(input: { dryRun: $dryRun })"))
        #expect(call.variables["dryRun"] == .bool(true))
    }

    @Test("自动打标签：0.31 传通配 ID 数组，未勾选的类别不下发")
    func autoTagModernShape() {
        var options = AutoTagOptions()
        options.studios = false
        let call = StashAPI.autoTagRequest(mutation: "metadataAutoTag", options: options)

        #expect(call.document.contains("AutoTagMetadataInput"))
        let input = call.variables["input"]
        #expect(input == .object(["performers": .array([.string("*")]), "tags": .array([.string("*")])]))
    }

    @Test("自动打标签：旧版传布尔，三个字段都带")
    func autoTagLegacyShape() {
        var options = AutoTagOptions()
        options.tags = false
        let call = StashAPI.autoTagRequest(mutation: "autoTag", options: options)

        #expect(call.document.contains("autoTag(input: { performers: $performers"))
        #expect(call.variables["performers"] == .bool(true))
        #expect(call.variables["tags"] == .bool(false))
    }

    @Test("扫描走 GraphQL 变更，服务端返回 true 即成功")
    func metadataScanSendsDocument() async throws {
        TaskStubState.shared.reset { _, _ in
            (200, #"{"data":{"metadataScan":true}}"#)
        }
        var options = ScanOptions()
        options.paths = ["/data/PT"]
        options.generatePreviews = true
        try await makeAPI().metadataScan(options)

        let body = try #require(TaskStubState.shared.bodies.first)
        #expect(taskQueryText(body).contains("metadataScan"))
        let variables = taskVariables(body)
        #expect(variables["paths"] as? [String] == ["/data/PT"])
        #expect(variables["scanGeneratePreviews"] as? Bool == true)
        #expect(variables["rescan"] == nil)
    }

    @Test("生成封面：探测到 metadataGenerate 后只开封面并带 sceneIDs")
    func generateCoversDetectsMutation() async throws {
        TaskStubState.shared.reset { _, data in
            let query = taskQueryText(String(decoding: data, as: UTF8.self))
            if query.contains(#"__type(name: "Mutation")"#) {
                return (200, #"{"data":{"__type":{"fields":[{"name":"metadataGenerate"}]}}}"#)
            }
            return (200, #"{"data":{"metadataGenerate":true}}"#)
        }

        try await makeAPI().generateCovers(sceneIDs: ["a", "b"])
        let body = try #require(TaskStubState.shared.bodies.last)
        #expect(taskQueryText(body).contains("metadataGenerate(input:"))
        let input = try #require(taskVariables(body))
        #expect(input["sceneIDs"] as? [String] == ["a", "b"])
        #expect(input["covers"] as? Bool == true)
        #expect(input["previews"] == nil)
    }

    // MARK: - 任务队列

    @Test("任务队列：子任务兼容字符串与对象，进度换算成 0~1")
    func jobQueueDecodesSubTasks() async throws {
        TaskStubState.shared.reset { _, _ in
            (200, #"""
            {"data":{"jobQueue":[
              {"id":"j1","status":"RUNNING","description":"Scanning","progress":42,
               "subTasks":["a",{"description":"b"}]},
              {"id":"j2","status":"CANCELLED"}
            ]}}
            """#)
        }

        let jobs = try await makeAPI().jobQueue()
        #expect(jobs.count == 2)
        #expect(jobs[0].id == "j1")
        #expect(jobs[0].subTasks == ["a", "b"])
        #expect(jobs[0].subtitle == "a / b")
        #expect(jobs[0].statusText == "执行中")
        #expect(jobs[0].progressFraction == 0.42)
        #expect(jobs[1].isFailed)
        #expect(jobs[1].statusText == "已取消")
        #expect(jobs[1].subtitle == "j2")
        #expect(jobs[1].progressFraction == nil)

        let body = try #require(TaskStubState.shared.bodies.first)
        #expect(taskQueryText(body).contains("subTasks"))
    }

    @Test("按 id 查任务：完整字段查询失败时退回精简队列")
    func findJobFallsBackToLiteQueue() async throws {
        TaskStubState.shared.reset { _, data in
            let query = taskQueryText(String(decoding: data, as: UTF8.self))
            if query.contains("progress") {
                return (400, #"{"errors":[{"message":"Cannot query field \"progress\""}]}"#)
            }
            return (200, #"{"data":{"jobQueue":[{"id":"job-1","status":"FINISHED","description":"done"}]}}"#)
        }

        let job = try await makeAPI().findJob("job-1")
        #expect(job?.status == "FINISHED")
        #expect(job?.statusKind == .finished)

        let missing = try await makeAPI().findJob("no-such-job")
        #expect(missing == nil)
    }

    // MARK: - 媒体库路径

    @Test("媒体库路径：stashes 为空时退回 libraryFolders，去重后排序")
    func libraryPathsFallback() async throws {
        TaskStubState.shared.reset { _, data in
            let query = taskQueryText(String(decoding: data, as: UTF8.self))
            if query.contains("stashes") {
                return (200, #"{"data":{"configuration":{"general":{"stashes":[]}}}}"#)
            }
            if query.contains("libraryFolders") {
                return (200, #"{"data":{"configuration":{"general":{"libraryFolders":[{"path":"/b"},{"path":"/a"},{"path":"/a"}]}}}}"#)
            }
            return (400, #"{"errors":[{"message":"unexpected"}]}"#)
        }

        let paths = await makeAPI().libraryPaths()
        #expect(paths == ["/a", "/b"])
    }

    // MARK: - 包与插件

    @Test("包类型枚举：取大小写不敏感的 scraper 值，找不到再按前缀退让")
    func packageTypeScraperDetection() async throws {
        TaskStubState.shared.reset { _, _ in
            (200, #"{"data":{"__type":{"enumValues":[{"name":"Plugin"},{"name":"Scraper"}]}}}"#)
        }
        let modern = await makeAPI().packageTypeScraper()
        #expect(modern == "Scraper")

        TaskStubState.shared.reset { _, _ in
            (200, #"{"data":{"__type":{"enumValues":[{"name":"Plugin"},{"name":"SCRAPERS"}]}}}"#)
        }
        let legacy = await makeAPI().packageTypeScraper()
        #expect(legacy == "SCRAPERS")
    }

    @Test("包选择集：requires 是对象时下钻，其余字段按标量直选")
    func packageSelectionSubSelectsRequires() async throws {
        TaskStubState.shared.reset { _, _ in
            (200, #"""
            {"data":{"__type":{"fields":[
              {"name":"package_id","type":{"kind":"NON_NULL","name":null,"ofType":{"kind":"SCALAR","name":"ID"}}},
              {"name":"name","type":{"kind":"SCALAR","name":"String"}},
              {"name":"version","type":{"kind":"SCALAR","name":"String"}},
              {"name":"date","type":{"kind":"SCALAR","name":"String"}},
              {"name":"sourceURL","type":{"kind":"SCALAR","name":"String"}},
              {"name":"requires","type":{"kind":"NON_NULL","name":null,
                "ofType":{"kind":"LIST","name":null,
                  "ofType":{"kind":"NON_NULL","name":null,
                    "ofType":{"kind":"OBJECT","name":"Package"}}}}}
            ]}}}
            """#)
        }

        let selection = await makeAPI().packageSelection(candidates: ["Package"])
        #expect(selection.contains("requires { package_id name version }"))
        #expect(selection.contains("package_id"))
        #expect(selection.contains("sourceURL"))
        #expect(!selection.contains("author"))
    }

    @Test("包选择集：introspection 不可用时用最小字段集")
    func packageSelectionFallback() async throws {
        TaskStubState.shared.reset { _, _ in
            (400, #"{"errors":[{"message":"introspection disabled"}]}"#)
        }
        let selection = await makeAPI().packageSelection(candidates: ["Package"])
        #expect(selection == StashAPI.packageMinFields)
    }

    @Test("已安装包查询带类型与裁剪后的选择集")
    func installedPackagesRequest() async throws {
        TaskStubState.shared.reset { _, data in
            let query = taskQueryText(String(decoding: data, as: UTF8.self))
            if query.contains(#"__type(name: "PackageType")"#) {
                return (200, #"{"data":{"__type":{"enumValues":[{"name":"Scraper"}]}}}"#)
            }
            if query.contains(#"__type(name: "Package")"#) {
                return (200, #"{"data":{"__type":{"fields":[
                  {"name":"package_id","type":{"kind":"SCALAR","name":"ID"}},
                  {"name":"name","type":{"kind":"SCALAR","name":"String"}}
                ]}}}"#)
            }
            return (200, #"{"data":{"installedPackages":[{"package_id":"tpdb","name":"TPDB","version":"1.2","sourceURL":"https://x/index.yml"}]}}"#)
        }

        let packages = try await makeAPI().installedPackages()
        #expect(packages.count == 1)
        #expect(packages[0].packageID == "tpdb")
        #expect(packages[0].display == "TPDB")
        #expect(packages[0].sourceURL == "https://x/index.yml")

        let body = try #require(TaskStubState.shared.bodies.last)
        #expect(taskQueryText(body).contains("installedPackages(type: $t)"))
        #expect(taskVariables(body)["t"] as? String == "Scraper")
    }

    @Test("可安装包：索引地址必须完整且被 trim，空地址不发请求")
    func availablePackagesTrimsSource() async throws {
        TaskStubState.shared.reset { _, _ in
            (200, #"{"data":{"availablePackages":[{"package_id":"a","name":"A"}]}}"#)
        }
        let api = makeAPI()
        let packages = try await api.availablePackages(source: "  https://x/index.yml  ")
        #expect(packages.count == 1)
        let body = try #require(TaskStubState.shared.bodies.last)
        #expect(taskVariables(body)["s"] as? String == "https://x/index.yml")

        let empty = try await api.availablePackages(source: "   ")
        #expect(empty.isEmpty)
    }

    @Test("安装包：PackageSpecInput 用 source_url，空列表直接返回不请求")
    func installPackagesBuildsSpecs() async throws {
        TaskStubState.shared.reset { _, data in
            let query = taskQueryText(String(decoding: data, as: UTF8.self))
            if query.contains(#"__type(name: "Mutation")"#) {
                return (200, #"{"data":{"__type":{"fields":[{"name":"installPackages"}]}}}"#)
            }
            if query.contains(#"__type(name: "PackageSpecInput")"#) {
                return (200, #"{"data":{"__type":{"inputFields":[{"name":"source_url"}]}}}"#)
            }
            if query.contains(#"__type(name: "PackageType")"#) {
                return (200, #"{"data":{"__type":{"enumValues":[{"name":"Scraper"}]}}}"#)
            }
            return (200, #"{"data":{"installPackages":"job-9"}}"#)
        }

        let api = makeAPI()
        let jobID = try await api.installPackages([
            PackageInstallSpec(id: "tpdb", source: "https://x/index.yml")
        ])
        #expect(jobID == "job-9")
        let body = try #require(TaskStubState.shared.bodies.last)
        let variables = taskVariables(body)
        #expect(variables["t"] as? String == "Scraper")
        let specs = try #require(variables["p"] as? [[String: Any]])
        #expect(specs.first?["id"] as? String == "tpdb")
        #expect(specs.first?["source_url"] as? String == "https://x/index.yml")

        let none = try await api.installPackages([])
        #expect(none.isEmpty)
    }

    @Test("服务端没有 installPackages / reloadScrapers 时按版本不支持报错")
    func installAndReloadGuard() async throws {
        TaskStubState.shared.reset { _, _ in
            (200, #"{"data":{"__type":{"fields":[{"name":"sceneUpdate"}]}}}"#)
        }
        let api = makeAPI()

        await #expect(throws: StashError.self) {
            _ = try await api.installPackages([PackageInstallSpec(id: "tpdb")])
        }
        await #expect(throws: StashError.self) {
            try await api.reloadScrapers()
        }
    }

    @Test("插件列表：任务 / 钩子 / 设置按对象解码")
    func pluginsDecoding() async throws {
        TaskStubState.shared.reset { _, _ in
            (200, #"""
            {"data":{"plugins":[
              {"id":"p1","name":"Plugin","description":"desc","url":"https://p","version":"1.0",
               "enabled":true,"tasks":[{"name":"t1"},{"name":""}],"hooks":[{"name":"h1"}],
               "settings":[{"name":"key","display_name":"Key","type":"STRING"}]}
            ]}}
            """#)
        }

        let plugins = try await makeAPI().plugins()
        #expect(plugins.count == 1)
        #expect(plugins[0].displayName == "Plugin")
        #expect(plugins[0].enabled)
        #expect(plugins[0].taskNames == ["t1"])
        #expect(plugins[0].hookNames == ["h1"])
        #expect(plugins[0].settings.first?.label == "Key")
    }

    // MARK: - 纯函数

    @Test("包解码：requires 兼容字符串与对象两种形状")
    func packageDecodingRequires() throws {
        let json = #"""
        {"package_id":"a","name":"A","version":"1","date":"2024-01-02",
         "sourceURL":"https://x","requires":["py_common",{"package_id":"b","name":"B"}]}
        """#
        let package = try JSONDecoder().decode(ScraperPackage.self, from: Data(json.utf8))
        #expect(package.requires == ["py_common", "B"])
        #expect(package.display == "A")
        #expect(package.metaLine == "a · v1 · 2024-01-02")
        #expect(package.matchKey == "a")
    }

    @Test("依赖补齐：递归拉取 requires 并跳过已安装的包")
    func withRequirementsPullsDependencies() {
        let available = [
            ScraperPackage(packageID: "x", name: "X", requires: ["py_common"]),
            ScraperPackage(packageID: "py_common", name: "py_common", requires: ["py_common_2"]),
            ScraperPackage(packageID: "py_common_2", name: "py_common_2"),
            ScraperPackage(packageID: "installed", name: "installed")
        ]
        let picked = [available[0]]
        let plan = ScraperPackagesModel.withRequirements(
            picked: picked,
            available: available,
            installed: [ScraperPackage(packageID: "installed")]
        )
        #expect(Set(plan.map(\.packageID)) == ["x", "py_common", "py_common_2"])
    }

    @Test("包排序：按日期倒序、空日期排最后，再按名称")
    func packageSorting() {
        let packages = [
            ScraperPackage(packageID: "old", name: "old", date: "2023-01-01"),
            ScraperPackage(packageID: "new", name: "new", date: "2025-06-01"),
            ScraperPackage(packageID: "none", name: "none"),
            ScraperPackage(packageID: "a", name: "a", date: "2023-01-01")
        ]
        let byDate = ScraperPackagesModel.sorted(packages, by: .updated)
        #expect(byDate.first?.packageID == "new")
        #expect(byDate.last?.packageID == "none")
        #expect(Array(byDate.map(\.packageID).dropFirst().prefix(2)) == ["a", "old"])

        let byName = ScraperPackagesModel.sorted(packages, by: .name)
        #expect(byName.map(\.display) == ["a", "new", "none", "old"])
    }

    @Test("路径短名只保留最后两段")
    func shortPath() {
        #expect(TasksModel.shortPath("/data/PT/SET/CSPL") == "…/SET/CSPL")
        #expect(TasksModel.shortPath("/data/PT") == "/data/PT")
        #expect(TasksModel.shortPath("C:\\data\\PT\\SET") == "…/PT/SET")
    }
}

// MARK: - 独立桩

private final class TaskStubState: @unchecked Sendable {
    static let shared = TaskStubState()

    private let lock = NSLock()
    private var responder: (@Sendable (URLRequest, Data) -> (Int, String))?
    private var recorded: [String] = []

    func reset(_ responder: @escaping @Sendable (URLRequest, Data) -> (Int, String)) {
        lock.lock()
        self.responder = responder
        recorded = []
        lock.unlock()
    }

    var bodies: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func respond(to request: URLRequest) -> (Int, String) {
        let body = Self.bodyData(request)
        lock.lock()
        recorded.append(String(decoding: body, as: UTF8.self))
        let handler = responder
        lock.unlock()
        return handler?(request, body) ?? (200, "{}")
    }

    private static func bodyData(_ request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let size = 4096
        var buffer = [UInt8](repeating: 0, count: size)
        while stream.hasBytesAvailable {
            let read = buffer.withUnsafeMutableBytes { raw -> Int in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return stream.read(base, maxLength: size)
            }
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

final class TaskStubURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (status, body) = TaskStubState.shared.respond(to: request)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "http://127.0.0.1:9999/graphql")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
