import Foundation
import Testing
@testable import StashGo

/// 用 URLProtocol 拦请求，验证传输层对状态码、GraphQL errors、空数据的分流。
@Suite(.serialized)
final class GraphQLTransportTests {
    private static let endpoint = URL(string: "http://127.0.0.1:9999/graphql")!

    private struct VersionPayload: Decodable, Sendable {
        struct Inner: Decodable, Sendable { let version: String }
        let version: Inner
    }

    private func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func send(apiKey: String = "secret") async throws -> VersionPayload {
        try await GraphQLTransport(session: session()).send(
            endpoint: Self.endpoint,
            apiKey: apiKey,
            query: "query { version { version } }",
            variables: [:],
            as: VersionPayload.self
        )
    }

    @Test("200 + data 正常解码，ApiKey 走请求头")
    func success() async throws {
        StubURLProtocol.responder = { request in
            #expect(request.value(forHTTPHeaderField: "ApiKey") == "secret")
            #expect(request.httpMethod == "POST")
            return StubURLProtocol.makeResponse(
                status: 200,
                body: #"{"data":{"version":{"version":"0.31.1"}}}"#
            )
        }
        let payload = try await send()
        #expect(payload.version.version == "0.31.1")
    }

    @Test("401 映射为 http 错误，并标记未授权")
    func unauthorized() async {
        StubURLProtocol.responder = { _ in
            StubURLProtocol.makeResponse(status: 401, body: #"{"message":"unauthorized"}"#)
        }
        do {
            _ = try await send()
            Issue.record("401 应当抛错")
        } catch let error as StashError {
            guard case .http(let status, let detail) = error else {
                Issue.record("期望 .http，实际 \(error)")
                return
            }
            #expect(status == 401)
            #expect(detail == "unauthorized")
            #expect(error.isUnauthorized)
        } catch {
            Issue.record("期望 StashError，实际 \(error)")
        }
    }

    @Test("200 但 errors 非空 → graphQL，并拼出服务端原话")
    func graphQLErrors() async {
        StubURLProtocol.responder = { _ in
            StubURLProtocol.makeResponse(
                status: 200,
                body: #"{"errors":[{"message":"Variable $id of non-null type ID! must not be null"}]}"#
            )
        }
        do {
            _ = try await send()
            Issue.record("errors 非空应当抛错")
        } catch let error as StashError {
            guard case .graphQL(let messages) = error else {
                Issue.record("期望 .graphQL，实际 \(error)")
                return
            }
            #expect(messages.count == 1)
            #expect(messages[0].contains("must not be null"))
        } catch {
            Issue.record("期望 StashError，实际 \(error)")
        }
    }

    @Test("data 为 null → empty")
    func emptyData() async {
        StubURLProtocol.responder = { _ in
            StubURLProtocol.makeResponse(status: 200, body: #"{"data":null}"#)
        }
        do {
            _ = try await send()
            Issue.record("空数据应当抛错")
        } catch let error as StashError {
            #expect(error == .empty)
        } catch {
            Issue.record("期望 StashError，实际 \(error)")
        }
    }
}

final class StubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var responder: (@Sendable (URLRequest) throws -> (HTTPURLResponse, Data))?

    static func makeResponse(status: Int, body: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: URL(string: "http://127.0.0.1:9999/graphql")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(body.utf8))
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let responder = Self.responder else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try responder(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
