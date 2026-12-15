import Foundation
import Testing
@testable import StashGo

/// 可推进的时钟：给 NetHealth 的冷却窗口做单测，不用真等 20 秒。
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_000)

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return date
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        defer { lock.unlock() }
        date = date.addingTimeInterval(seconds)
    }
}

/// M8 网络自愈：阈值 2、冷却 20 秒、成功清零。
struct NetHealthTests {
    private func makeHealth(clock: TestClock = TestClock()) -> NetHealth {
        NetHealth(now: { clock.now })
    }

    @Test("连续两次链路失败才触发一次，触发后计数归零")
    func thresholdFiresOnce() async {
        let health = makeHealth()
        let first = await health.noteFailure()
        #expect(first == false)
        let countAfterFirst = await health.consecutiveFailures
        #expect(countAfterFirst == 1)
        let second = await health.noteFailure()
        #expect(second)
        let countAfterFire = await health.consecutiveFailures
        #expect(countAfterFire == 0)
    }

    @Test("冷却期内不重复触发，冷却结束后下一次失败即触发")
    func cooldownSuppressesTrigger() async {
        let clock = TestClock()
        let health = makeHealth(clock: clock)

        let first = await health.noteFailure()
        #expect(first == false)
        let second = await health.noteFailure()
        #expect(second)

        // 冷却期内连续失败只累计、不触发。
        clock.advance(5)
        let cooling1 = await health.noteFailure()
        let cooling2 = await health.noteFailure()
        #expect(cooling1 == false)
        #expect(cooling2 == false)
        let coolingCount = await health.consecutiveFailures
        #expect(coolingCount == 2)

        // 冷却结束：下一次失败立即触发并清零。
        clock.advance(NetHealth.cooldown)
        let afterCooldown = await health.noteFailure()
        #expect(afterCooldown)
        let countAfterFire = await health.consecutiveFailures
        #expect(countAfterFire == 0)
    }

    @Test("成功一次清零：抖动被成功打断后重新累计")
    func successResetsCount() async {
        let health = makeHealth()
        let first = await health.noteFailure()
        #expect(first == false)
        await health.noteSuccess()
        let countAfterFire = await health.consecutiveFailures
        #expect(countAfterFire == 0)
        let afterSuccess = await health.noteFailure()
        #expect(afterSuccess == false)
        let second = await health.noteFailure()
        #expect(second)
    }

    @Test("reset 清零计数：重新从 0 累计")
    func resetClearsCount() async {
        let health = makeHealth()
        let first = await health.noteFailure()
        #expect(first == false)
        await health.reset()
        let countAfterFire = await health.consecutiveFailures
        #expect(countAfterFire == 0)
        let afterReset = await health.noteFailure()
        #expect(afterReset == false)
        let second = await health.noteFailure()
        #expect(second)
    }
}
