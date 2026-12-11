import Foundation

/// Stash 客户端（M1 范围：连接 + 版本；40 个 GraphQL 操作按 FEATURE_MAP 逐步补齐）。
///
/// 用 actor 而不是 struct，是因为「当前槽位 / 连续失败计数 / 冷却时间」是要跨请求
/// 演进的状态，必须串行化。一次 `query` 的行为与 Flutter 版对齐：
/// - query 失败换另一条地址重试一次（变更不重试，避免重复写入）；
/// - 两条都失败才把错误抛给 UI；
/// - 每次请求都记 NetLog。
actor StashAPI {
    struct State: Sendable {
        var activeSlot: AddrSlot
        var endpoints: [AddrSlot: URL]
        var latencyMs: [AddrSlot: Int]
        var consecutiveFailures: Int
    }

    private let transport: GraphQLTransport
    private let log: NetLog
    private let apiKey: String
    private let endpoints: [AddrSlot: URL]

    private var activeSlot: AddrSlot
    private var latencyMs: [AddrSlot: Int] = [:]
    private var consecutiveFailures = 0
    /// 刚切换过就再失败时，短期内不再反复横跳。
    private var cooldownUntil: Date?
    private static let cooldown: TimeInterval = 20

    init(
        profile: ServerProfile,
        apiKey: String,
        transport: GraphQLTransport = GraphQLTransport(),
        log: NetLog,
        preferredSlot: AddrSlot? = nil
    ) {
        self.transport = transport
        self.log = log
        self.apiKey = apiKey
        self.endpoints = profile.endpoints
        if let preferredSlot, profile.endpoints[preferredSlot] != nil {
            self.activeSlot = preferredSlot
        } else {
            self.activeSlot = profile.preferredSlot
        }
    }

    // MARK: - 诊断

    func state() -> State {
        State(
            activeSlot: activeSlot,
            endpoints: endpoints,
            latencyMs: latencyMs,
            consecutiveFailures: consecutiveFailures
        )
    }

    // MARK: - M1：版本

    private struct VersionPayload: Decodable, Sendable {
        struct Inner: Decodable, Sendable { let version: String }
        let version: Inner
    }

    func version() async throws -> String {
        let payload: VersionPayload = try await query("query { version { version } }")
        return payload.version.version
    }

    // MARK: - 请求骨架

    /// 唯一出口。后续 40 个操作都走它，不各自摆弄 URLSession。
    private func query<Response: Decodable & Sendable>(
        _ document: String,
        variables: [String: JSONValue] = [:]
    ) async throws -> Response {
        let isMutation = document
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .hasPrefix("mutation")

        var attemptedFallback = false
        while true {
            guard let endpoint = endpoints[activeSlot] else {
                // 当前槽位没配地址：能换就换，不能换直接报地址缺失。
                if let other = fallbackSlot(), !attemptedFallback {
                    attemptedFallback = true
                    activeSlot = other
                    continue
                }
                throw StashError.invalidURL("没有可用的服务器地址")
            }

            let started = Date()
            do {
                let result: Response = try await transport.send(
                    endpoint: endpoint,
                    apiKey: apiKey,
                    query: document,
                    variables: variables,
                    as: Response.self
                )
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                latencyMs[activeSlot] = elapsed
                consecutiveFailures = 0
                await log.append(
                    level: .info,
                    method: "POST",
                    url: endpoint.absoluteString,
                    status: 200,
                    milliseconds: elapsed,
                    message: "ok"
                )
                return result
            } catch {
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                consecutiveFailures += 1
                await log.append(
                    level: .error,
                    method: "POST",
                    url: endpoint.absoluteString,
                    status: nil,
                    milliseconds: elapsed,
                    message: (error as? StashError)?.errorDescription ?? error.localizedDescription
                )

                // 变更绝不重试；鉴权失败也不必换地址。
                if isMutation || (error as? StashError)?.isUnauthorized == true {
                    throw error
                }
                guard !attemptedFallback,
                      let other = fallbackSlot(),
                      (cooldownUntil ?? .distantPast) <= .now
                else { throw error }

                attemptedFallback = true
                activeSlot = other
                cooldownUntil = Date().addingTimeInterval(Self.cooldown)
            }
        }
    }

    private func fallbackSlot() -> AddrSlot? {
        AddrSlot.allCases.first { $0 != activeSlot && endpoints[$0] != nil }
    }
}
