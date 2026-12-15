import Foundation

/// 请求健康度：只统计**链路层**失败，连续失败达到阈值就触发一次自愈。
///
/// 行为对齐 Flutter 的 `lib/api/net_health.dart`：
/// - 阈值 2：一次抖动不重建会话，两次才认为连接池或链路真出问题；
/// - 冷却 20 秒：触发后计数归零，冷却期内再失败不重复触发；
/// - 成功一次即清零；没有「双侧测速 / 自动选路」等 Flutter 未实现的能力。
///
/// 自愈动作（重建 URLSession、记日志）由持有方在 `noteFailure` 返回 true 时执行，
/// 这里只负责计数与节流，便于单测。
actor NetHealth {
    static let threshold = 2
    static let cooldown: TimeInterval = 20

    private let threshold: Int
    private let cooldown: TimeInterval
    private let now: @Sendable () -> Date

    private(set) var consecutiveFailures = 0
    private var lastTrigger = Date.distantPast

    init(
        threshold: Int = NetHealth.threshold,
        cooldown: TimeInterval = NetHealth.cooldown,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.threshold = threshold
        self.cooldown = cooldown
        self.now = now
    }

    /// 一次请求成功：连续失败计数清零。
    func noteSuccess() {
        consecutiveFailures = 0
    }

    /// 记录一次链路层失败；返回 true 表示本次触发了自愈（调用方去重建会话）。
    @discardableResult
    func noteFailure() -> Bool {
        consecutiveFailures += 1
        let cooling = now().timeIntervalSince(lastTrigger) < cooldown
        guard consecutiveFailures >= threshold, !cooling else { return false }
        consecutiveFailures = 0
        lastTrigger = now()
        return true
    }

    /// 手动改地址 / 重置配置后清零计数。
    func reset() {
        consecutiveFailures = 0
    }
}
