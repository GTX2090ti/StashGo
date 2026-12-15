import Foundation
import Observation

/// 应用级设置：服务器档案、当前档案、外观、安全开关、网络超时。
///
/// 三条来自 Flutter 版的教训：
/// 1. **同步载入**：初始化时就把设置读出来，之后才允许创建任何 URLSession，
///    否则冷启动会静默回落到默认超时（Flutter 1.2.14 修过）。
/// 2. **API Key 不放这里**：进 Keychain，按 `profile.<UUID>` 取。
/// 3. **文件损坏不崩**：坏档改名保留，从空列表开始，并在设置页提示。
@MainActor
@Observable
final class SettingsStore {
    private(set) var profiles: [ServerProfile] = []
    private(set) var currentProfileID: UUID?
    private(set) var appearance: Appearance = .system
    private(set) var language: AppLanguage = .system
    private(set) var safeMode = false
    private(set) var biometricLock = false
    /// 本次会话是否已通过生物识别验证。内存态，重启即失效（对齐 Flutter 的
    /// `unlockedThisSession`）。
    private(set) var unlockedThisSession = false
    private(set) var lastSwitchReason = ""
    private(set) var lastLatencyMs = -1
    private(set) var requestTimeout: TimeInterval = 10
    private(set) var resourceTimeout: TimeInterval = 15
    /// Keychain 不可用时置 false，设置页提示「以非安全方式保存」。
    private(set) var storageAvailable = true

    private let directory: URL
    private var defaults: UserDefaults

    private enum Keys {
        static let current = "current_profile"
        static let appearance = "appearance"
        static let language = "language"
        static let safeMode = "safe_mode"
        static let biometricLock = "biometric_lock"
        static let requestTimeout = "request_timeout"
        static let resourceTimeout = "resource_timeout"
        static let lastSwitchReason = "switch_reason"
    }

    init(directory: URL? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        loadProfiles()
        loadPreferences()
        // 模型层（toast / 错误文案）不经过 SwiftUI Environment，靠这个静态值取语言。
        L10n.current = language
    }

    // MARK: - 派生

    var currentProfile: ServerProfile? {
        guard let currentProfileID else { return nil }
        return profiles.first { $0.id == currentProfileID }
    }

    var hasProfile: Bool { currentProfile != nil }

    func apiKey(for profile: ServerProfile) -> String {
        KeychainStore.read(account: profile.keychainAccount) ?? ""
    }

    // MARK: - 档案

    @discardableResult
    func saveProfile(
        name: String,
        lanURL: String,
        wanURL: String,
        apiKey: String,
        replacing id: UUID? = nil
    ) throws -> ServerProfile {
        let profile = ServerProfile(
            id: id ?? UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "我的服务器" : name,
            lanURL: URLNormalizer.base(lanURL),
            wanURL: URLNormalizer.base(wanURL)
        )

        do {
            try KeychainStore.save(apiKey, account: profile.keychainAccount)
            storageAvailable = true
        } catch {
            // 不因为钥匙串失败而阻止登录：标记降级，设置页会提示。
            storageAvailable = false
        }

        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        currentProfileID = profile.id
        persistProfiles()
        return profile
    }

    func deleteProfile(_ id: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        let profile = profiles[index]
        KeychainStore.delete(account: profile.keychainAccount)
        profiles.remove(at: index)
        if currentProfileID == id {
            currentProfileID = profiles.first?.id
        }
        persistProfiles()
    }

    func selectProfile(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        currentProfileID = id
        persistProfiles()
    }

    // MARK: - 偏好

    func setAppearance(_ value: Appearance) {
        appearance = value
        defaults.set(value.rawValue, forKey: Keys.appearance)
    }

    func setLanguage(_ value: AppLanguage) {
        language = value
        L10n.current = value
        defaults.set(value.rawValue, forKey: Keys.language)
    }

    func setSafeMode(_ value: Bool) {
        safeMode = value
        defaults.set(value, forKey: Keys.safeMode)
    }

    /// 关闭生物识别锁时同时清掉会话解锁标记（与 Flutter 的 `setBiometricLock` 一致）。
    func setBiometricLock(_ value: Bool) {
        biometricLock = value
        if !value { unlockedThisSession = false }
        defaults.set(value, forKey: Keys.biometricLock)
    }

    /// 验证通过：本会话不再拦截。
    func markUnlocked() {
        unlockedThisSession = true
    }

    /// 回前台 / 手动锁定时要求重新验证。
    func resetUnlocked() {
        unlockedThisSession = false
    }

    func setTimeout(request: TimeInterval?, resource: TimeInterval?) {
        if let request { self.requestTimeout = max(3, request) }
        if let resource { self.resourceTimeout = max(5, resource) }
        defaults.set(self.requestTimeout, forKey: Keys.requestTimeout)
        defaults.set(self.resourceTimeout, forKey: Keys.resourceTimeout)
    }

    func noteSwitch(reason: String, latencyMs: Int) {
        lastSwitchReason = reason
        lastLatencyMs = latencyMs
        defaults.set(reason, forKey: Keys.lastSwitchReason)
    }

    // MARK: - 持久化

    private var profilesFile: URL { directory.appending(path: "profiles.json") }

    private struct ProfilesDocument: Codable {
        var profiles: [ServerProfile]
        var current: UUID?
    }

    private func loadProfiles() {
        guard let data = try? Data(contentsOf: profilesFile) else { return }
        do {
            let document = try JSONDecoder().decode(ProfilesDocument.self, from: data)
            profiles = document.profiles
            currentProfileID = document.current.flatMap { candidate in
                document.profiles.contains { $0.id == candidate } ? candidate : nil
            }
        } catch {
            // 坏档改名留证，不阻塞启动。
            let backup = directory.appending(path: "profiles.corrupt.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: profilesFile, to: backup)
        }
    }

    private func persistProfiles() {
        let document = ProfilesDocument(profiles: profiles, current: currentProfileID)
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(document)
            try data.write(to: profilesFile, options: .atomic)
        } catch {
            storageAvailable = false
        }
    }

    private func loadPreferences() {
        if let raw = defaults.string(forKey: Keys.appearance),
           let value = Appearance(rawValue: raw) {
            appearance = value
        }
        if let raw = defaults.string(forKey: Keys.language),
           let value = AppLanguage(rawValue: raw) {
            language = value
        }
        safeMode = defaults.bool(forKey: Keys.safeMode)
        biometricLock = defaults.bool(forKey: Keys.biometricLock)
        lastSwitchReason = defaults.string(forKey: Keys.lastSwitchReason) ?? ""

        let request = defaults.double(forKey: Keys.requestTimeout)
        if request > 0 { requestTimeout = request }
        let resource = defaults.double(forKey: Keys.resourceTimeout)
        if resource > 0 { resourceTimeout = resource }
    }
}
