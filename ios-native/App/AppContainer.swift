import Foundation
import Observation

/// 依赖装配：设置、日志、网络会话、API 构造。
///
/// 会话在设置载入之后构造，并按超时值缓存——这是 Flutter 版踩过的坑
/// （超时只存在内存里，冷启动静默回默认值）。
@MainActor
@Observable
final class AppContainer {
    let settings: SettingsStore
    let log: NetLog
    /// 请求健康度：连续两次链路层失败就重建 URLSession（丢弃吊死的连接）。
    let health = NetHealth()
    /// 批量任务跨档案、跨页面存活（与 Flutter 的全局单例语义一致）。
    let batch = BatchTaskCenter()
    /// 启动里程碑：全局单例，列表模型直接打点，不必层层传参。
    let metrics = LaunchMetrics.shared

    @ObservationIgnored private var cachedSession: URLSession?
    @ObservationIgnored private var cachedStamp = ""

    init(settings: SettingsStore = SettingsStore(), log: NetLog = NetLog()) {
        self.settings = settings
        self.log = log
        metrics.begin()
    }

    /// 超时改了会重建会话，不必重启 App。
    var session: URLSession {
        let stamp = "\(settings.requestTimeout)-\(settings.resourceTimeout)"
        if let cachedSession, cachedStamp == stamp {
            return cachedSession
        }
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = settings.requestTimeout
        configuration.timeoutIntervalForResource = settings.resourceTimeout
        configuration.waitsForConnectivity = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration)
        cachedSession = session
        cachedStamp = stamp
        return session
    }

    func api(for profile: ServerProfile, preferredSlot: AddrSlot? = nil) -> StashAPI {
        StashAPI(
            profile: profile,
            apiKey: settings.apiKey(for: profile),
            transport: GraphQLTransport(session: session),
            log: log,
            preferredSlot: preferredSlot,
            health: health,
            onRepeatedFailure: { [weak self] reason in
                await MainActor.run { self?.rebuildSession(reason: reason) }
            }
        )
    }

    /// 连续链路失败：丢掉当前连接池重开一个，并记一条日志（对齐 Flutter 的
    /// `ApiSession.reset`）。旧会话的 close 会取消它在途请求。
    private func rebuildSession(reason: String) {
        cachedSession?.invalidateAndCancel()
        cachedSession = nil
        cachedStamp = ""
        let message = L10n.t("查询链路失败（{reason}），重建会话丢弃吊死连接", ["reason": reason])
        Task { await log.append(
            level: .warning,
            method: "SESSION",
            url: "—",
            status: nil,
            milliseconds: 0,
            message: message
        ) }
    }

    /// 登录页的「连接」：拿到版本号视为连通，并把延迟与槽位记到设置里。
    func probe(profile: ServerProfile, apiKey: String) async throws -> ProbeResult {
        let candidate = StashAPI(
            profile: profile,
            apiKey: apiKey,
            transport: GraphQLTransport(session: session),
            log: log,
            health: health,
            onRepeatedFailure: { [weak self] reason in
                await MainActor.run { self?.rebuildSession(reason: reason) }
            }
        )
        let started = Date()
        let version = try await candidate.version()
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        let state = await candidate.state()
        return ProbeResult(version: version, latencyMs: elapsed, slot: state.activeSlot)
    }

    struct ProbeResult: Sendable {
        let version: String
        let latencyMs: Int
        let slot: AddrSlot
    }
}
