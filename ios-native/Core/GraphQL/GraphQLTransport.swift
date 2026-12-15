import Foundation

/// 无状态的 GraphQL 传输层：一次请求 = 一次 POST，不含选路与重试。
///
/// 重试策略在 `StashAPI`（换槽位重试一次）与调用方（query 重试、mutation 不重试）里，
/// 与 Flutter 版保持一致：变更绝不自动重试，避免重复写入。
struct GraphQLTransport: Sendable {
    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// 与 Flutter 版 `_queryOnce` 对齐：ApiKey 走请求头，10 秒默认超时，错误尽力带出服务端原因。
    func send<Response: Decodable & Sendable>(
        endpoint: URL,
        apiKey: String,
        query: String,
        variables: [String: JSONValue],
        as responseType: Response.Type,
        timeout: TimeInterval = 10
    ) async throws -> Response {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            request.setValue(apiKey, forHTTPHeaderField: "ApiKey")
        }
        request.httpBody = try JSONEncoder().encode(
            RequestBody(query: query, variables: variables)
        )

        let data: Data
        let response: URLResponse
        // Instruments 里按 category=network 看每次请求的耗时分布（含解码）。
        let interval = PerformanceMetrics.network.beginInterval("graphql")
        defer { PerformanceMetrics.network.endInterval("graphql", interval) }
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw StashError.transport(Self.describe(error))
        } catch {
            throw StashError.transport(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw StashError.transport("不是 HTTP 响应")
        }

        if http.statusCode != 200 {
            throw StashError.http(status: http.statusCode, detail: Self.detail(from: data))
        }

        let envelope: Envelope<Response>
        do {
            envelope = try JSONDecoder().decode(Envelope<Response>.self, from: data)
        } catch {
            throw StashError.decoding(Self.shortDescription(of: error))
        }

        if let errors = envelope.errors, !errors.isEmpty {
            let messages = errors.map(\.message).filter { !$0.isEmpty }
            // Stash 对不支持的字段 / mutation 会回 "not implemented"：单独成类，
            // 让 UI 说「版本不支持」而不是把服务端原文甩给用户，也不触发换地址重试。
            if let unsupported = messages.first(where: {
                $0.localizedCaseInsensitiveContains("not implemented")
            }) {
                throw StashError.notImplemented(Self.shortFeature(from: unsupported))
            }
            throw StashError.graphQL(messages: messages.isEmpty ? ["未知 GraphQL 错误"] : messages)
        }

        guard let payload = envelope.data else {
            throw StashError.empty
        }
        return payload
    }

    // MARK: - 内部类型

    private struct RequestBody: Encodable {
        let query: String
        let variables: [String: JSONValue]
    }

    private struct Envelope<Payload: Decodable>: Decodable {
        struct Failure: Decodable { let message: String }
        let data: Payload?
        let errors: [Failure]?
    }

    // MARK: - 错误摘要

    private static func describe(_ error: URLError) -> String {
        switch error.code {
        case .timedOut: return "连接超时"
        case .cannotFindHost, .cannotConnectToHost: return "连不上服务器"
        case .notConnectedToInternet, .networkConnectionLost: return "网络不可用"
        case .appTransportSecurityRequiresSecureConnection: return "被 ATS 拦截（检查是否 http）"
        default: return error.localizedDescription
        }
    }

    /// 非 200 时尽量把服务端说的话带出来：先看 GraphQL errors，再看 message 字段，最后截 body。
    private static func detail(from data: Data) -> String {
        guard !data.isEmpty else { return "" }
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errors = object["errors"] as? [[String: Any]] {
                let messages = errors.compactMap { $0["message"] as? String }.filter { !$0.isEmpty }
                if !messages.isEmpty { return messages.joined(separator: "；") }
            }
            if let message = object["message"] as? String, !message.isEmpty {
                return message
            }
        }
        let text = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(text.prefix(160))
    }

    /// 把 "not implemented: xxx" 截成一句可展示的说明。
    private static func shortFeature(from message: String) -> String {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            let suffix = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !suffix.isEmpty { return String(suffix.prefix(80)) }
        }
        return String(trimmed.prefix(80))
    }

    private static func shortDescription(of error: Error) -> String {
        if let decoding = error as? DecodingError {
            switch decoding {
            case .keyNotFound(let key, _): return "缺少字段 \(key.stringValue)"
            case .typeMismatch(let type, let context):
                return "字段类型不符 \(context.codingPath.map(\.stringValue).joined(separator: "."))（期望 \(type)）"
            case .valueNotFound(_, let context):
                return "字段为空 \(context.codingPath.map(\.stringValue).joined(separator: "."))"
            case .dataCorrupted(let context):
                return "数据损坏 \(context.codingPath.map(\.stringValue).joined(separator: "."))"
            @unknown default: return "解码失败"
            }
        }
        return error.localizedDescription
    }
}
