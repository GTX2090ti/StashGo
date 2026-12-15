import Foundation
import Observation
import os

/// 性能观测：启动里程碑 + Instruments 可用的 signpost。
///
/// 冷启动到首屏的目标是 ≤ 1.5s（内网），拆成两段更容易定位：
/// - **首帧**：根视图第一次出现在屏幕上（`RootView.onAppear`）；
/// - **首屏数据**：短片列表第一批数据渲染完成（`SceneListModel` 首次成功加载）。
///
/// 真机剖面在 Instruments 里按 subsystem `com.gtx2090ti.stashgo.native` 过滤，
/// category 有 `network` / `image` / `launch` 三个。
@MainActor
@Observable
final class LaunchMetrics {
    static let shared = LaunchMetrics()

    private(set) var startedAt: Date
    private(set) var firstFrameAt: Date?
    private(set) var firstPageAt: Date?

    init(startedAt: Date = Date()) {
        self.startedAt = startedAt
    }

    /// App 装配时调用，把起点对齐到进程启动附近。
    func begin(at date: Date = Date()) {
        startedAt = date
        firstFrameAt = nil
        firstPageAt = nil
    }

    func markFirstFrame(at date: Date = Date()) {
        guard firstFrameAt == nil else { return }
        firstFrameAt = date
        PerformanceMetrics.launch.emitEvent("first-frame")
    }

    /// 只记第一次：先打开的页签（短片或收藏）算首屏。
    func markFirstPage(at date: Date = Date()) {
        guard firstPageAt == nil else { return }
        firstPageAt = date
        PerformanceMetrics.launch.emitEvent("first-page")
    }

    var firstFrameMilliseconds: Int? {
        guard let firstFrameAt else { return nil }
        return Self.milliseconds(from: startedAt, to: firstFrameAt)
    }

    var firstPageMilliseconds: Int? {
        guard let firstPageAt else { return nil }
        return Self.milliseconds(from: startedAt, to: firstPageAt)
    }

    nonisolated static func milliseconds(from start: Date, to end: Date) -> Int {
        max(0, Int((end.timeIntervalSince(start) * 1000).rounded()))
    }
}

/// signpost 句柄集中在这里，避免各层各自拼 subsystem 字符串。
enum PerformanceMetrics {
    private static let subsystem = "com.gtx2090ti.stashgo.native"

    static let network = OSSignposter(subsystem: subsystem, category: "network")
    static let image = OSSignposter(subsystem: subsystem, category: "image")
    static let launch = OSSignposter(subsystem: subsystem, category: "launch")
}
