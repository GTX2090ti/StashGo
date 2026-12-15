import Foundation

/// Stash 客户端：选路 + 换槽重试 + 所有 GraphQL 操作。
///
/// 用 actor 而不是 struct，是因为「当前槽位 / 连续失败计数 / 冷却时间」是要跨请求
/// 演进的状态，必须串行化。一次请求的行为与 Flutter 版对齐：
/// - query 在**链路层失败**（超时 / 连不上 / 5xx）时换另一条地址重试一次；
/// - 变更（mutation）绝不重试，避免重复写入；
/// - 401 / GraphQL errors / 解码失败换地址也没用，直接抛给 UI；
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
    /// 链路层失败计数（阈值 2 / 冷却 20 秒）；换槽重试之外的全局自愈由它触发。
    private let health: NetHealth?
    /// 连续链路失败触发时回调一次（AppContainer 用它重建 URLSession）。
    private let onRepeatedFailure: (@Sendable (String) async -> Void)?

    private var activeSlot: AddrSlot
    private var latencyMs: [AddrSlot: Int] = [:]
    private var consecutiveFailures = 0
    /// 刚切换过就再失败时，短期内不再反复横跳。
    private var cooldownUntil: Date?
    private static let cooldown: TimeInterval = 20

    /// 削刮器包相关探测结果（`PackageType` 枚举值与各对象类型的字段种类）。
    /// 放在这里而不是扩展里：Swift 扩展不能加存储属性，而这两份探测每次
    /// 打开包页都要用，重复问服务端纯属浪费（对齐 Flutter 的静态缓存）。
    var packageTypeCache: String?
    var typeFieldCache: [String: [String: String]] = [:]

    init(
        profile: ServerProfile,
        apiKey: String,
        transport: GraphQLTransport = GraphQLTransport(),
        log: NetLog,
        preferredSlot: AddrSlot? = nil,
        health: NetHealth? = nil,
        onRepeatedFailure: (@Sendable (String) async -> Void)? = nil
    ) {
        self.transport = transport
        self.log = log
        self.apiKey = apiKey
        self.endpoints = profile.endpoints
        self.health = health
        self.onRepeatedFailure = onRepeatedFailure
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

    // MARK: - 版本

    private struct VersionPayload: Decodable, Sendable {
        struct Inner: Decodable, Sendable { let version: String }
        let version: Inner
    }

    func version() async throws -> String {
        let payload: VersionPayload = try await request("query { version { version } }")
        return payload.version.version
    }

    // MARK: - Introspection（按实例缓存，换档案 / 换地址自然失效）

    private var mutationFieldCache: Set<String>?
    private var inputFieldCache: [String: Set<String>] = [:]
    private var objectFieldCache: [String: Set<String>] = [:]
    private var sceneFilterHasStudios: Bool?

    /// Mutation 类型支持哪些字段。0.31+ 把 generate / autoTag / clean 改名为
    /// metadataGenerate / metadataAutoTag / metadataClean，写回前先探测一次。
    func mutationFields() async -> Set<String> {
        if let mutationFieldCache { return mutationFieldCache }
        let fields = await fields(of: "Mutation", input: false)
        if !fields.isEmpty { mutationFieldCache = fields }
        return fields
    }

    /// 某个 Input 类型支持哪些字段（按版本裁剪可选参数）。
    func inputFields(_ typeName: String) async -> Set<String> {
        if let cached = inputFieldCache[typeName] { return cached }
        let fields = await fields(of: typeName, input: true)
        if !fields.isEmpty { inputFieldCache[typeName] = fields }
        return fields
    }

    /// 某个对象类型（Performer / Studio / …）支持哪些字段。
    /// 详情查询用它裁剪选择集：旧版服务器缺 `death_date` 这类字段时整条查询会报错，
    /// 与 Flutter 版 `performerFields()` / `studioFields()` 的口径一致。
    func objectFields(_ typeName: String) async -> Set<String> {
        if let cached = objectFieldCache[typeName] { return cached }
        let fields = await fields(of: typeName, input: false)
        if !fields.isEmpty { objectFieldCache[typeName] = fields }
        return fields
    }

    /// `SceneFilterType` 是否有 `studios`（0.31+）。没有就得退回旧的 `studio_id`。
    func sceneFilterSupportsStudios() async -> Bool {
        if let sceneFilterHasStudios { return sceneFilterHasStudios }
        let fields = await inputFields("SceneFilterType")
        // 探测失败按新版处理：旧版服务器会在那一路被 catch 掉，不影响其余三路。
        let has = fields.isEmpty || fields.contains("studios")
        sceneFilterHasStudios = has
        return has
    }

    private func fields(of typeName: String, input: Bool) async -> Set<String> {
        let key = input ? "inputFields" : "fields"
        let document = """
            query { __type(name: "\(typeName)") { \(key) { name } } }
            """
        do {
            let payload: TypeFieldsPayload = try await request(document)
            let list = input ? payload.__type?.inputFields : payload.__type?.fields
            return Set((list ?? []).compactMap(\.name).filter { !$0.isEmpty })
        } catch {
            return []
        }
    }

    private struct TypeFieldsPayload: Decodable, Sendable {
        struct TypeInfo: Decodable, Sendable {
            struct Field: Decodable, Sendable { let name: String? }
            let fields: [Field]?
            let inputFields: [Field]?
        }
        let __type: TypeInfo?
    }

    // MARK: - 请求骨架

    /// 唯一出口。所有操作都走它，不各自摆弄 URLSession。
    /// - Parameters:
    ///   - timeout: 秒。批量 / 刮削这类慢操作由调用方放宽（对齐 Flutter 的 15~180s）。
    func request<Response: Decodable & Sendable>(
        _ document: String,
        variables: [String: JSONValue] = [:],
        timeout: TimeInterval = 10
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
                    as: Response.self,
                    timeout: timeout
                )
                let elapsed = Int(Date().timeIntervalSince(started) * 1000)
                latencyMs[activeSlot] = elapsed
                consecutiveFailures = 0
                await health?.noteSuccess()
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
                let stashError = error as? StashError
                let message = stashError?.errorDescription ?? error.localizedDescription
                await log.append(
                    level: .error,
                    method: "POST",
                    url: endpoint.absoluteString,
                    status: nil,
                    milliseconds: elapsed,
                    message: message
                )

                // 只有链路层失败才计入健康度：401 / GraphQL errors / 解码失败
                // 说明链路是通的，重建会话没用。
                if let stashError, case .transport = stashError {
                    let fired = await health?.noteFailure() ?? false
                    if fired, let onRepeatedFailure {
                        await onRepeatedFailure(message)
                    }
                }

                // 变更绝不重试；换地址只对链路层失败有意义。
                guard !isMutation,
                      stashError?.allowsAlternativeAddress ?? true,
                      !attemptedFallback,
                      let other = fallbackSlot(),
                      (cooldownUntil ?? .distantPast) <= .now
                else { throw error }

                attemptedFallback = true
                activeSlot = other
                cooldownUntil = Date().addingTimeInterval(Self.cooldown)
                await log.append(
                    level: .warning,
                    method: "POST",
                    url: endpoint.absoluteString,
                    status: nil,
                    milliseconds: elapsed,
                    message: "切换到\(other.label)地址重试一次"
                )
            }
        }
    }

    private func fallbackSlot() -> AddrSlot? {
        AddrSlot.allCases.first { $0 != activeSlot && endpoints[$0] != nil }
    }
}
