import Foundation
import Testing
@testable import StashGo

/// 从请求体里取 GraphQL 查询文本（未转义）。
private func libraryQueryText(_ data: Data) -> String {
    guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let query = json["query"] as? String
    else { return "" }
    return query
}

/// 资料库数据层：详情字段裁剪、删除 mutation 选择、合并 / 更新请求体。
@Suite(.serialized)
struct StashAPILibraryTests {
    private func makeAPI() -> StashAPI {
        let profile = ServerProfile(
            name: "测试",
            lanURL: "http://127.0.0.1:9999",
            wanURL: ""
        )
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LibraryStubURLProtocol.self]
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

    @Test("演员详情按 introspection 裁剪缺失字段")
    func performerDetailTrimsFields() async throws {
        LibraryStubState.shared.reset { _, data in
            let query = libraryQueryText(data)
            if query.contains("__type(name: \"Performer\")") {
                return (200, #"{"data":{"__type":{"fields":[{"name":"id"},{"name":"name"},{"name":"tags"}]}}}"#)
            }
            return (200, #"{"data":{"findPerformer":{"id":"p1","name":"Alice","tags":[{"id":"t1","name":"tag"}]}}}"#)
        }

        let performer = try await makeAPI().performer(id: "p1")
        #expect(performer?.name == "Alice")
        #expect(performer?.tags.first?.id == "t1")
        #expect(LibraryStubState.shared.count == 2)

        let query = try #require(LibraryStubState.shared.bodies.last)
        #expect(query.contains("FindPerformer"))
        #expect(query.contains("tags { id name }"))
        #expect(!query.contains("death_date"))
        #expect(!query.contains("career_start"))
    }

    @Test("删除演员在没有 performerDestroy 时回退 destroyPerformer")
    func deletePerformerFallsBack() async throws {
        LibraryStubState.shared.reset { _, data in
            let query = libraryQueryText(data)
            if query.contains("__type(name: \"Mutation\")") {
                return (200, #"{"data":{"__type":{"fields":[{"name":"updatePerformer"}]}}}"#)
            }
            return (200, #"{"data":{"destroyPerformer":true}}"#)
        }

        try await makeAPI().deletePerformer(id: "p1")
        #expect(LibraryStubState.shared.count == 2)

        let body = try #require(LibraryStubState.shared.bodies.last)
        #expect(body.contains("destroyPerformer"))
        #expect(!body.contains("performerDestroy"))
        let input = try #require(variables(from: body)["input"] as? [String: Any])
        #expect(input["id"] as? String == "p1")
    }

    @Test("删除演员优先使用新版 performerDestroy")
    func deletePerformerUsesNewMutation() async throws {
        LibraryStubState.shared.reset { _, data in
            let query = libraryQueryText(data)
            if query.contains("__type(name: \"Mutation\")") {
                return (200, #"{"data":{"__type":{"fields":[{"name":"performerDestroy"},{"name":"studioDestroy"}]}}}"#)
            }
            return (200, #"{"data":{"performerDestroy":true}}"#)
        }

        try await makeAPI().deletePerformer(id: "p9")
        let body = try #require(LibraryStubState.shared.bodies.last)
        #expect(body.contains("performerDestroy"))
    }

    @Test("演员合并请求体：source 数组 + destination")
    func mergePerformersRequest() async throws {
        LibraryStubState.shared.reset { _, _ in
            (200, #"{"data":{"performerMerge":{"id":"p2"}}}"#)
        }

        try await makeAPI().mergePerformers(sources: ["a", "b"], destination: "p2")
        let body = try #require(LibraryStubState.shared.bodies.first)
        #expect(body.contains("PerformerMerge"))
        let input = try #require(variables(from: body)["input"] as? [String: Any])
        #expect(input["source"] as? [String] == ["a", "b"])
        #expect(input["destination"] as? String == "p2")
    }

    @Test("标签分页把页码、搜索词与排序放进 filter")
    func findTagsPagedRequest() async throws {
        LibraryStubState.shared.reset { _, _ in
            (200, #"{"data":{"findTags":{"count":2,"tags":[{"id":"1","name":"a"},{"id":"2","name":"b"}]}}}"#)
        }

        let result = try await makeAPI().findTagsPaged(
            page: 2,
            perPage: 100,
            q: " ab ",
            sort: "name",
            direction: "ASC"
        )
        #expect(result.count == 2)
        #expect(result.items.count == 2)

        let body = try #require(LibraryStubState.shared.bodies.first)
        let filter = try #require(variables(from: body)["filter"] as? [String: Any])
        #expect(filter["page"] as? Int == 2)
        #expect(filter["per_page"] as? Int == 100)
        #expect(filter["q"] as? String == "ab")
        #expect(filter["sort"] as? String == "name")
        #expect(filter["direction"] as? String == "ASC")
    }

    @Test("工作室更新：parent_id 清空用 null")
    func updateStudioSendsNullParent() async throws {
        LibraryStubState.shared.reset { _, _ in
            (200, #"{"data":{"studioUpdate":{"id":"s1"}}}"#)
        }

        try await makeAPI().updateStudio(
            id: "s1",
            fields: ["name": .string("X"), "parent_id": .null]
        )
        let body = try #require(LibraryStubState.shared.bodies.first)
        #expect(body.contains("studioUpdate"))
        let input = try #require(variables(from: body)["input"] as? [String: Any])
        #expect(input["id"] as? String == "s1")
        #expect(input["name"] as? String == "X")
        #expect(input["parent_id"] is NSNull)
    }

    @Test("集合更新请求体带 id 与原样字段")
    func updateGroupRequest() async throws {
        LibraryStubState.shared.reset { _, _ in
            (200, #"{"data":{"groupUpdate":{"id":"g1"}}}"#)
        }

        try await makeAPI().updateGroup(
            id: "g1",
            fields: [
                "studio_id": .null,
                "tag_ids": .array([.string("t1")])
            ]
        )
        let body = try #require(LibraryStubState.shared.bodies.first)
        #expect(body.contains("GroupUpdate"))
        let input = try #require(variables(from: body)["input"] as? [String: Any])
        #expect(input["id"] as? String == "g1")
        #expect(input["studio_id"] is NSNull)
        #expect(input["tag_ids"] as? [String] == ["t1"])
    }

    @Test("新建工作室把 extra 字段合并进 input")
    func createStudioWithExtra() async throws {
        LibraryStubState.shared.reset { _, data in
            let query = libraryQueryText(data)
            if query.contains("__type(name: \"Mutation\")") {
                return (200, #"{"data":{"__type":{"fields":[{"name":"studioCreate"}]}}}"#)
            }
            return (200, #"{"data":{"studioCreate":{"id":"s2"}}}"#)
        }

        let id = try await makeAPI().createStudio(
            name: "New",
            extra: ["rating100": .int(80)]
        )
        #expect(id == "s2")
        let body = try #require(LibraryStubState.shared.bodies.last)
        let input = try #require(variables(from: body)["input"] as? [String: Any])
        #expect(input["name"] as? String == "New")
        #expect(input["rating100"] as? Int == 80)
    }
}

// MARK: - 独立桩

private final class LibraryStubState: @unchecked Sendable {
    static let shared = LibraryStubState()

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

final class LibraryStubURLProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let (status, body) = LibraryStubState.shared.respond(to: request)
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
