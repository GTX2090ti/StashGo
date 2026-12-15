import Foundation
import Testing
@testable import StashGo

/// 用独立 URLProtocol 拦请求：验证 FindScenes / UpdateScene 的请求体、
/// 变更不重试、查询遇 5xx 换槽重试、以及「not implemented」的错误分类。
@Suite(.serialized)
struct StashAPISceneTests {
    private func makeAPI(wanURL: String = "") -> StashAPI {
        let profile = ServerProfile(
            name: "测试",
            lanURL: "http://127.0.0.1:9999",
            wanURL: wanURL
        )
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SceneStubURLProtocol.self]
        return StashAPI(
            profile: profile,
            apiKey: "test-key",
            transport: GraphQLTransport(session: URLSession(configuration: configuration)),
            log: NetLog()
        )
    }

    private func variables(from body: String) -> [String: Any] {
        guard let data = body.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let variables = json["variables"] as? [String: Any]
        else { return [:] }
        return variables
    }

    @Test("FindScenes 使用卡片字段，分页与搜索词进 filter")
    func findScenesRequest() async throws {
        SceneStubState.shared.reset { _, _ in
            (200, #"{"data":{"findScenes":{"count":1,"scenes":[{"id":"1","title":"t","files":[{"height":1080,"duration":60}]}]}}}"#)
        }
        let result = try await makeAPI().findScenes(
            page: 2,
            perPage: 60,
            q: " abc ",
            sort: "rating",
            direction: "ASC"
        )
        #expect(result.count == 1)
        #expect(result.items.first?.title == "t")
        #expect(result.items.first?.duration == 60)

        let body = try #require(SceneStubState.shared.bodies.first)
        #expect(body.contains("FindScenes"))
        #expect(body.contains("caption_type"))
        #expect(body.contains("play_count"))
        // 列表不取简介与完整文件路径（体积大头）。
        #expect(!body.contains("details"))
        #expect(!body.contains("mod_time"))

        let vars = variables(from: body)
        let filter = try #require(vars["filter"] as? [String: Any])
        #expect(filter["page"] as? Int == 2)
        #expect(filter["per_page"] as? Int == 60)
        #expect(filter["sort"] as? String == "rating")
        #expect(filter["direction"] as? String == "ASC")
        #expect(filter["q"] as? String == "abc")
        #expect(vars["sf"] == nil)
    }

    @Test("有筛选时 scene_filter 带上 studios / INCLUDES 与 depth")
    func findScenesWithFilter() async throws {
        SceneStubState.shared.reset { _, _ in
            (200, #"{"data":{"findScenes":{"count":0,"scenes":[]}}}"#)
        }
        var filter = SceneFilter()
        filter.studios = ["s1"]
        filter.organized = true
        _ = try await makeAPI().findScenes(filter: filter)

        let body = try #require(SceneStubState.shared.bodies.first)
        let vars = variables(from: body)
        let sceneFilter = try #require(vars["sf"] as? [String: Any])
        let studios = try #require(sceneFilter["studios"] as? [String: Any])
        #expect(studios["modifier"] as? String == "INCLUDES")
        #expect(studios["depth"] as? Int == -1)
        #expect(sceneFilter["organized"] as? Bool == true)
    }

    @Test("UpdateScene 只提交传入的差异字段（并带上 id）")
    func updateSceneSendsOnlyDiff() async throws {
        SceneStubState.shared.reset { _, _ in
            (200, #"{"data":{"sceneUpdate":{"id":"1"}}}"#)
        }
        try await makeAPI().updateScene(id: "1", fields: ["title": .string("新标题")])

        let body = try #require(SceneStubState.shared.bodies.first)
        #expect(body.contains("mutation UpdateScene"))
        let input = try #require(variables(from: body)["input"] as? [String: Any])
        #expect(input["id"] as? String == "1")
        #expect(input["title"] as? String == "新标题")
        #expect(input["details"] == nil)
        #expect(input["rating100"] == nil)
    }

    @Test("空差异不发请求")
    func emptyDiffSkipsRequest() async throws {
        SceneStubState.shared.reset { _, _ in
            (200, #"{"data":{"sceneUpdate":{"id":"1"}}}"#)
        }
        try await makeAPI().updateScene(id: "1", fields: [:])
        #expect(SceneStubState.shared.count == 0)
    }

    @Test("变更遇 500 不重试（避免重复写入）")
    func mutationDoesNotRetry() async {
        SceneStubState.shared.reset { _, _ in
            (500, #"{"errors":[{"message":"boom"}]}"#)
        }
        let api = makeAPI(wanURL: "http://10.0.0.2:9999")
        await #expect(throws: StashError.self) {
            try await api.updateScene(id: "1", fields: ["organized": .bool(true)])
        }
        #expect(SceneStubState.shared.count == 1)
    }

    @Test("查询遇 5xx 换另一条地址重试一次")
    func queryRetriesOnServerError() async {
        SceneStubState.shared.reset { _, _ in
            (503, #"{"message":"unavailable"}"#)
        }
        let api = makeAPI(wanURL: "http://10.0.0.2:9999")
        do {
            _ = try await api.findScenes()
            Issue.record("503 应当抛错")
        } catch let error as StashError {
            guard case .http(let status, _) = error else {
                Issue.record("期望 .http，实际 \(error)")
                return
            }
            #expect(status == 503)
        } catch {
            Issue.record("期望 StashError，实际 \(error)")
        }
        #expect(SceneStubState.shared.count == 2)
    }

    @Test("not implemented 归到版本不支持，不触发换地址")
    func notImplementedMapping() async {
        SceneStubState.shared.reset { _, _ in
            (200, #"{"errors":[{"message":"not implemented: sceneAddPlay"}]}"#)
        }
        let api = makeAPI(wanURL: "http://10.0.0.2:9999")
        do {
            _ = try await api.addPlay(sceneID: "1")
            Issue.record("应当抛错")
        } catch let error as StashError {
            guard case .notImplemented(let feature) = error else {
                Issue.record("期望 .notImplemented，实际 \(error)")
                return
            }
            #expect(feature == "sceneAddPlay")
            #expect(!error.allowsAlternativeAddress)
        } catch {
            Issue.record("期望 StashError，实际 \(error)")
        }
        #expect(SceneStubState.shared.count == 1)
    }

    @Test("批量写回每块显式带 ids，标签用 BulkUpdateIds")
    func bulkUpdateInput() async throws {
        SceneStubState.shared.reset { _, _ in
            (200, #"{"data":{"bulkSceneUpdate":[]}}"#)
        }
        try await makeAPI().bulkUpdateScenes(ids: ["1", "2"], fields: ["organized": .bool(true)])

        let body = try #require(SceneStubState.shared.bodies.first)
        #expect(body.contains("BulkSceneUpdate"))
        let input = try #require(variables(from: body)["input"] as? [String: Any])
        #expect(input["ids"] as? [String] == ["1", "2"])
        #expect(input["organized"] as? Bool == true)
    }
}

// MARK: - 独立桩

private final class SceneStubState: @unchecked Sendable {
    static let shared = SceneStubState()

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

    var count: Int { bodies.count }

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

final class SceneStubURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (status, body) = SceneStubState.shared.respond(to: request)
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
