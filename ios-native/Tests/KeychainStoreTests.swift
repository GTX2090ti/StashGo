import Foundation
import Testing
@testable import StashGo

struct KeychainStoreTests {
    @Test("写入、读取、覆盖、删除")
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
