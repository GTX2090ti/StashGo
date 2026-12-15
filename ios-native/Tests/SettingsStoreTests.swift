import Foundation
import Testing
@testable import StashGo

@Suite(.serialized)
struct SettingsStoreTests {
    @MainActor
    private func makeStores() -> (SettingsStore, URL, UserDefaults) {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: "stashgo-tests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: "stashgo.tests.\(UUID().uuidString)")!
        return (SettingsStore(directory: directory, defaults: defaults), directory, defaults)
    }

    @Test("保存档案后落盘，重启仍能读到")
    @MainActor
    func profilesPersistAcrossLaunches() throws {
        let (store, directory, defaults) = makeStores()
        #expect(store.profiles.isEmpty)
        #expect(!store.hasProfile)

        let profile = try store.saveProfile(
            name: "家",
            lanURL: "192.168.2.180:9999",
            wanURL: "",
            apiKey: "test-key"
        )

        #expect(store.currentProfileID == profile.id)
        #expect(store.hasProfile)
        #expect(store.currentProfile?.lanURL == "http://192.168.2.180:9999")
        #expect(FileManager.default.fileExists(
            atPath: directory.appending(path: "profiles.json").path
        ))

        let reloaded = SettingsStore(directory: directory, defaults: defaults)
        #expect(reloaded.profiles.count == 1)
        #expect(reloaded.currentProfile?.name == "家")
        KeychainStore.delete(account: profile.keychainAccount)
    }

    @Test("偏好写进 UserDefaults，重启沿用")
    @MainActor
    func preferencesPersist() {
        let (store, directory, defaults) = makeStores()
        store.setAppearance(.dark)
        store.setLanguage(.ja)
        store.setSafeMode(true)
        store.setBiometricLock(true)
        store.setTimeout(request: 12, resource: 40)

        let reloaded = SettingsStore(directory: directory, defaults: defaults)
        #expect(reloaded.appearance == .dark)
        #expect(reloaded.language == .ja)
        #expect(reloaded.safeMode)
        #expect(reloaded.biometricLock)
        #expect(reloaded.requestTimeout == 12)
        #expect(reloaded.resourceTimeout == 40)
    }

    @Test("会话解锁标记：验证通过置位，关闭生物锁与回前台重置")
    @MainActor
    func sessionUnlockFlag() {
        let (store, directory, defaults) = makeStores()

        store.setBiometricLock(true)
        #expect(!store.unlockedThisSession)

        store.markUnlocked()
        #expect(store.unlockedThisSession)

        // 回前台要求重新验证
        store.resetUnlocked()
        #expect(!store.unlockedThisSession)

        // 验证通过后再关闭开关：标记一并清掉（与 Flutter 的 setBiometricLock 一致）
        store.markUnlocked()
        store.setBiometricLock(false)
        #expect(!store.unlockedThisSession)

        // 标记是内存态：重启后回到未解锁
        let reloaded = SettingsStore(directory: directory, defaults: defaults)
        #expect(!reloaded.unlockedThisSession)
    }

    @Test("删除当前档案后自动切到剩下那个")
    @MainActor
    func deletingCurrentFallsBack() throws {
        let (store, directory, defaults) = makeStores()
        let first = try store.saveProfile(name: "A", lanURL: "10.0.0.1:9999", wanURL: "", apiKey: "k1")
        let second = try store.saveProfile(name: "B", lanURL: "10.0.0.2:9999", wanURL: "", apiKey: "k2")
        #expect(store.currentProfileID == second.id)

        store.deleteProfile(second.id)
        #expect(store.currentProfileID == first.id)

        let reloaded = SettingsStore(directory: directory, defaults: defaults)
        #expect(reloaded.profiles.map(\.name) == ["A"])
        KeychainStore.delete(account: first.keychainAccount)
        KeychainStore.delete(account: second.keychainAccount)
    }

    @Test("坏档改名留证，不阻塞启动")
    @MainActor
    func corruptedFileDoesNotCrash() throws {
        let (_, directory, defaults) = makeStores()
        try Data("这不是 JSON".utf8).write(to: directory.appending(path: "profiles.json"))

        let store = SettingsStore(directory: directory, defaults: defaults)
        #expect(store.profiles.isEmpty)
        #expect(FileManager.default.fileExists(
            atPath: directory.appending(path: "profiles.corrupt.json").path
        ))
    }

    @Test("重复保存同一档案是更新而不是新增")
    @MainActor
    func savingSameProfileUpdatesInPlace() throws {
        let (store, _, _) = makeStores()
        let created = try store.saveProfile(name: "家", lanURL: "10.0.0.1:9999", wanURL: "", apiKey: "k")
        let updated = try store.saveProfile(
            name: "家（改）",
            lanURL: "10.0.0.9:9999",
            wanURL: "",
            apiKey: "k2",
            replacing: created.id
        )
        #expect(store.profiles.count == 1)
        #expect(updated.id == created.id)
        #expect(store.currentProfile?.name == "家（改）")
        KeychainStore.delete(account: created.keychainAccount)
    }
}
