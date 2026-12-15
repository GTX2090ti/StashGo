import Foundation
import Testing
@testable import StashGo

/// 从请求体里取 GraphQL 查询文本（未转义）。
private func scrapeQueryText(_ data: Data) -> String {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let query = json["query"] as? String
    else { return "" }
    return query
}

private func scrapeVariables(_ body: String) -> [String: Any] {
    guard let data = body.data(using: .utf8),
          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let variables = json["variables"] as? [String: Any]
    else { return [:] }
    return variables
}

/// M4 数据层：刮削源 / 三模式查询 / 写回语义 / 去重 / 合并 / 删除。
@Suite(.serialized)
struct StashAPIScrapeTests {
    private func makeAPI() -> StashAPI {
        let profile = ServerProfile(
            name: "测试",
            lanURL: "http://127.0.0.1:9999",
            wanURL: ""
        )
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ScrapeStubURLProtocol.self]
        return StashAPI(
            profile: profile,
            apiKey: "test-key",
            transport: GraphQLTransport(session: URLSession(configuration: configuration)),
            log: NetLog()
        )
    }

    // MARK: - 源

    @Test("刮削器列表解析 supported_scrapes 并传 SCENE 类型")
    func listScrapersParsesCapabilities() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"""
            {"data":{"listScrapers":[
              {"id":"s1","name":"TPDB","scene":{"supported_scrapes":["FRAGMENT","NAME"]},
               "performer":{"supported_scrapes":["NAME"]}}
            ]}}
            """#)
        }

        let scrapers = try await makeAPI().scrapers(kind: .scene)
        #expect(scrapers.count == 1)
        #expect(scrapers.first?.name == "TPDB")
        #expect(scrapers.first?.supportsFragment(.scene) == true)
        #expect(scrapers.first?.supportsName(.scene) == true)

        let body = try #require(ScrapeStubState.shared.bodies.first)
        let variables = scrapeVariables(body)
        #expect(variables["types"] as? [String] == ["SCENE"])
    }

    @Test("Stash-box 列表按数组顺序返回，供 stash_box_index 使用")
    func stashBoxesOrder() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"{"data":{"configuration":{"general":{"stashBoxes":[{"name":"Box A","endpoint":"https://a"},{"name":"","endpoint":"https://b"}]}}}}"#)
        }

        let boxes = try await makeAPI().stashBoxes()
        #expect(boxes.count == 2)
        #expect(boxes[0].name == "Box A")
        #expect(boxes[0].endpoint == "https://a")
        #expect(boxes[1].displayName == "Stash-box")
    }

    // MARK: - 查询

    @Test("短片按名称刮削：输入 query，studio / tags 正确解码")
    func scrapeSceneByName() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"""
            {"data":{"scrapeSingleScene":[
              {"title":"A","date":"2020-01-01",
               "studio":{"stored_id":"s1","name":"Studio"},
               "tags":[{"stored_id":"t1","name":"Tag"}]},
              null
            ]}}
            """#)
        }

        let results = try await makeAPI().scrapeSceneByName(
            source: .scraper(id: "s1"),
            term: "  abc  "
        )
        #expect(results.count == 1)
        #expect(results.first?.title == "A")
        #expect(results.first?.studio?.name == "Studio")
        #expect(results.first?.tags.first?.storedID == "t1")

        let body = try #require(ScrapeStubState.shared.bodies.first)
        #expect(body.contains("ScrapeSingleScene"))
        let variables = scrapeVariables(body)
        let source = try #require(variables["source"] as? [String: Any])
        #expect(source["scraper_id"] as? String == "s1")
        let input = try #require(variables["input"] as? [String: Any])
        #expect(input["query"] as? String == "abc")
    }

    @Test("短片片段刮削传 scene_id")
    func scrapeSceneFragmentInput() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"{"data":{"scrapeSingleScene":[]}}"#)
        }

        _ = try await makeAPI().scrapeSceneFragment(
            source: .stashBox(index: 0),
            sceneID: "sc-1"
        )
        let body = try #require(ScrapeStubState.shared.bodies.first)
        let variables = scrapeVariables(body)
        let source = try #require(variables["source"] as? [String: Any])
        #expect(source["stash_box_index"] as? Int == 0)
        let input = try #require(variables["input"] as? [String: Any])
        #expect(input["scene_id"] as? String == "sc-1")
    }

    @Test("演员片段刮削传 performer_input（0.31.1 不支持 performer_id）")
    func scrapePerformerFragmentInput() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"{"data":{"scrapeSinglePerformer":[{"name":"Alice","aliases":"A, B"}]}}"#)
        }

        let results = try await makeAPI().scrapePerformerFragment(
            source: .scraper(id: "p-scraper"),
            performerInput: ["name": .string("Alice")]
        )
        #expect(results.first?.aliases == "A, B")

        let body = try #require(ScrapeStubState.shared.bodies.first)
        let variables = scrapeVariables(body)
        let input = try #require(variables["input"] as? [String: Any])
        let performerInput = try #require(input["performer_input"] as? [String: Any])
        #expect(performerInput["name"] as? String == "Alice")
        #expect(input["performer_id"] == nil)
    }

    @Test("演员 URL 刮削返回单条结果")
    func scrapePerformerURL() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"{"data":{"scrapePerformerURL":{"name":"Alice","country":"US"}}}"#)
        }

        let results = try await makeAPI().scrapePerformerURL("https://example.com/a")
        #expect(results.count == 1)
        #expect(results.first?.country == "US")
    }

    @Test("工作室按名称刮削返回单条结果")
    func scrapeStudioByName() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"{"data":{"scrapeSingleStudio":{"stored_id":"st1","name":"Studio"}}}"#)
        }

        let result = try await makeAPI().scrapeStudioByName(
            source: .stashBox(index: 0),
            term: " Studio "
        )
        #expect(result?.name == "Studio")

        let body = try #require(ScrapeStubState.shared.bodies.first)
        let variables = scrapeVariables(body)
        let input = try #require(variables["input"] as? [String: Any])
        #expect(input["query"] as? String == "Studio")
    }

    // MARK: - 写回

    @Test("短片写回：标签取并集、默认保留本地工作室")
    func applySceneKeepsStudioAndUnionsTags() async throws {
        ScrapeStubState.shared.reset { _, data in
            let query = scrapeQueryText(data)
            if query.contains("FindScene") {
                return (200, #"""
                {"data":{"findScene":{"id":"sc-1",
                  "studio":{"id":"s-local","name":"Local"},
                  "tags":[{"id":"t-local","name":"local"}]}}}
                """#)
            }
            return (200, #"{"data":{"sceneUpdate":{"id":"sc-1"}}}"#)
        }

        let changed = try await makeAPI().applyScrapedScene(
            ScrapedScene(
                title: "New",
                studio: ScrapedStudio(storedID: "s-new", name: "New Studio"),
                tags: [ScrapedTag(storedID: "t-new", name: "new")]
            ),
            targetID: "sc-1",
            includeImage: false
        )
        #expect(changed == 2)

        let bodies = ScrapeStubState.shared.bodies
        #expect(bodies.count == 2)
        let update = try #require(bodies.last)
        let input = try #require(scrapeVariables(update)["input"] as? [String: Any])
        #expect(input["id"] as? String == "sc-1")
        #expect(input["title"] as? String == "New")
        #expect(input["studio_id"] == nil)
        let tagIDs = try #require(input["tag_ids"] as? [String])
        #expect(Set(tagIDs) == ["t-local", "t-new"])
    }

    @Test("短片写回：关闭保留工作室时写入 studio_id")
    func applySceneWritesStudioWhenNotKeeping() async throws {
        ScrapeStubState.shared.reset { _, data in
            let query = scrapeQueryText(data)
            if query.contains("FindScene") {
                return (200, #"{"data":{"findScene":{"id":"sc-1","studio":{"id":"s-local","name":"Local"}}}}"#)
            }
            return (200, #"{"data":{"sceneUpdate":{"id":"sc-1"}}}"#)
        }

        _ = try await makeAPI().applyScrapedScene(
            ScrapedScene(studio: ScrapedStudio(storedID: "s-new", name: "New")),
            targetID: "sc-1",
            includeImage: false,
            keepOriginalStudio: false
        )
        let update = try #require(ScrapeStubState.shared.bodies.last)
        let input = try #require(scrapeVariables(update)["input"] as? [String: Any])
        #expect(input["studio_id"] as? String == "s-new")
    }

    @Test("演员写回：别名拆数组、身高体重转 int、从业年限拼字符串")
    func applyPerformerFields() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"{"data":{"performerUpdate":{"id":"p1"}}}"#)
        }

        let changed = try await makeAPI().applyScrapedPerformer(
            ScrapedPerformer(
                name: "Alice",
                aliases: "A, B",
                height: "170",
                weight: "55",
                careerStart: "2010",
                careerEnd: "2020",
                details: "bio"
            ),
            targetID: "p1",
            includeImage: false,
            keepOriginalName: false
        )
        #expect(changed == 6)

        let body = try #require(ScrapeStubState.shared.bodies.first)
        let input = try #require(scrapeVariables(body)["input"] as? [String: Any])
        #expect(input["name"] as? String == "Alice")
        #expect(input["alias_list"] as? [String] == ["A", "B"])
        #expect(input["height_cm"] as? Int == 170)
        #expect(input["weight"] as? Int == 55)
        #expect(input["career_length"] as? String == "2010 - 2020")
        #expect(input["details"] as? String == "bio")
        #expect(input["tag_ids"] == nil)
    }

    @Test("演员写回：writeName = false 时跳过 name")
    func applyPerformerSkipsNameOnClash() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"{"data":{"performerUpdate":{"id":"p1"}}}"#)
        }

        _ = try await makeAPI().applyScrapedPerformer(
            ScrapedPerformer(name: "Alice", details: "bio"),
            targetID: "p1",
            includeImage: false,
            keepOriginalName: false,
            writeName: false
        )
        let body = try #require(ScrapeStubState.shared.bodies.first)
        let input = try #require(scrapeVariables(body)["input"] as? [String: Any])
        #expect(input["name"] == nil)
        #expect(input["details"] as? String == "bio")
    }

    @Test("工作室写回只提交链接与图片")
    func applyStudioFields() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"{"data":{"studioUpdate":{"id":"st1"}}}"#)
        }

        let changed = try await makeAPI().applyScrapedStudio(
            ScrapedStudio(name: "Studio", urls: ["https://example.com"]),
            targetID: "st1",
            includeImage: false
        )
        #expect(changed == 1)
        let body = try #require(ScrapeStubState.shared.bodies.first)
        let input = try #require(scrapeVariables(body)["input"] as? [String: Any])
        #expect(input["urls"] as? [String] == ["https://example.com"])
        #expect(input["id"] as? String == "st1")
    }

    // MARK: - 去重 / 合并 / 删除

    @Test("去重请求带距离与时长差，保留服务端分组")
    func duplicateScenesRequest() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"""
            {"data":{"findDuplicateScenes":[
              [{"id":"1","title":"A"},{"id":"2","title":"B"}],
              [{"id":"3","title":"C"}],
              []
            ]}}
            """#)
        }

        let groups = try await makeAPI().findDuplicateScenes(distance: 8, durationDiff: 30)
        #expect(groups.count == 3)
        #expect(groups[0].count == 2)
        #expect(groups[1].first?.title == "C")
        #expect(groups[2].isEmpty)

        let body = try #require(ScrapeStubState.shared.bodies.first)
        let variables = scrapeVariables(body)
        #expect(variables["distance"] as? Int == 8)
        #expect(variables["duration_diff"] as? Double == 30)
    }

    @Test("短片合并：source / destination 与播放历史开关")
    func mergeScenesRequest() async throws {
        ScrapeStubState.shared.reset { _, _ in
            (200, #"{"data":{"sceneMerge":{"id":"dest"}}}"#)
        }

        try await makeAPI().mergeScenes(sources: ["a", "b"], destination: "dest")
        let body = try #require(ScrapeStubState.shared.bodies.first)
        let input = try #require(scrapeVariables(body)["input"] as? [String: Any])
        #expect(input["source"] as? [String] == ["a", "b"])
        #expect(input["destination"] as? String == "dest")
        #expect(input["play_history"] as? Bool == true)
        #expect(input["o_history"] as? Bool == true)
    }

    @Test("删除短片在没有 sceneDestroy 时回退 destroyScene")
    func deleteSceneFallsBack() async throws {
        ScrapeStubState.shared.reset { _, data in
            let query = scrapeQueryText(data)
            if query.contains("__type(name: \"Mutation\")") {
                return (200, #"{"data":{"__type":{"fields":[{"name":"sceneUpdate"}]}}}"#)
            }
            return (200, #"{"data":{"destroyScene":true}}"#)
        }

        try await makeAPI().deleteScene(id: "sc-1")
        let body = try #require(ScrapeStubState.shared.bodies.last)
        #expect(body.contains("destroyScene"))
        #expect(!body.contains("sceneDestroy"))
        let variables = scrapeVariables(body)
        #expect(variables["id"] as? String == "sc-1")
        #expect(variables["delete_file"] as? Bool == false)
        #expect(variables["delete_generated"] as? Bool == false)
    }
}

// MARK: - 独立桩

private final class ScrapeStubState: @unchecked Sendable {
    static let shared = ScrapeStubState()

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

final class ScrapeStubURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (status, body) = ScrapeStubState.shared.respond(to: request)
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
