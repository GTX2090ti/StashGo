import Foundation
import Testing
@testable import StashGo

/// M7 性能观测：启动里程碑的毫秒换算与幂等打点。
@Suite(.serialized)
struct LaunchMetricsTests {
    @Test("首帧 / 首屏按起点换算毫秒，未打点为 nil")
    @MainActor
    func milestonesConvertToMilliseconds() {
        let start = Date(timeIntervalSince1970: 1_000)
        let metrics = LaunchMetrics(startedAt: start)
        #expect(metrics.firstFrameMilliseconds == nil)
        #expect(metrics.firstPageMilliseconds == nil)

        metrics.markFirstFrame(at: start.addingTimeInterval(0.412))
        metrics.markFirstPage(at: start.addingTimeInterval(1.037))
        #expect(metrics.firstFrameMilliseconds == 412)
        #expect(metrics.firstPageMilliseconds == 1037)
    }

    @Test("重复打点只保留第一次，begin 会重置")
    @MainActor
    func marksAreIdempotent() {
        let start = Date(timeIntervalSince1970: 2_000)
        let metrics = LaunchMetrics(startedAt: start)
        metrics.markFirstPage(at: start.addingTimeInterval(0.8))
        metrics.markFirstPage(at: start.addingTimeInterval(5))
        #expect(metrics.firstPageMilliseconds == 800)

        metrics.begin(at: start.addingTimeInterval(10))
        #expect(metrics.firstPageMilliseconds == nil)
        #expect(metrics.firstFrameMilliseconds == nil)
    }

    @Test("毫秒换算不为负，跨起点前后都成立")
    func millisecondsClampAndRound() {
        let start = Date(timeIntervalSince1970: 3_000)
        #expect(LaunchMetrics.milliseconds(from: start, to: start.addingTimeInterval(0.0004)) == 0)
        #expect(LaunchMetrics.milliseconds(from: start, to: start.addingTimeInterval(0.5)) == 500)
        // 时钟回拨的极端情况不倒扣
        #expect(LaunchMetrics.milliseconds(from: start, to: start.addingTimeInterval(-2)) == 0)
    }
}
