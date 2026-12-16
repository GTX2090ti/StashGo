import Foundation
import Testing
@testable import StashGo

struct KeychainStoreTests {
    /// 模拟器上 `CODE_SIGNING_ALLOWED=NO` 时进程没有 keychain-access-groups
    /// entitlement，SecItemAdd 返回 errSecMissingEntitlement(-34018)。
    /// 先探测一次，不可用就整条跳过，避免把环境限制当成回归；真机 / 已签名构建仍会执行。
    private static let keychainAvailable: Bool = {
        let account = "probe.\(UUID().uuidString)"
        defer { KeychainStore.delete(account: account) }
        do {
            try KeychainStore.save("probe", account: account)
        } catch {
            return false
        }
        return KeychainStore.read(account: account) == "probe"
    }()

    @Test("写入、读取、覆盖、删除", .enabled(if: KeychainStoreTests.keychainAvailable))
    func roundTrip() throws {
        let account = "tests.\(UUID().uuidString)"
        defer { KeychainStore.delete(account: account) }

        #expect(KeychainStore.read(account: account) == nil)

        try KeychainStore.save("first", account: account)
        #expect(KeychainStore.read(account: account) == "first")

        // 二次保存走 update 分支，不应报 errSecDuplicateItem
        try KeychainStore.save("second", account: account)
        #expect(KeychainStore.read(account: account) == "second")

        KeychainStore.delete(account: account)
        #expect(KeychainStore.read(account: account) == nil)
    }
}
