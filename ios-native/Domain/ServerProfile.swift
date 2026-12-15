import Foundation
import SwiftUI

/// 一台 Stash 服务器的档案：内网 / 外网两个地址，共用一个 API Key。
///
/// API Key 不进这个结构体（它会被编码进 JSON 文件），单独存 Keychain，
/// 以 `profile.<UUID>` 为 account。
struct ServerProfile: Identifiable, Codable, Sendable, Equatable {
    var id: UUID
    var name: String
    var lanURL: String
    var wanURL: String

    init(id: UUID = UUID(), name: String, lanURL: String, wanURL: String = "") {
        self.id = id
        self.name = name
        self.lanURL = lanURL
        self.wanURL = wanURL
    }

    /// Keychain 里的 account 名。
    var keychainAccount: String { "profile.\(id.uuidString)" }

    var endpoints: [AddrSlot: URL] {
        var result: [AddrSlot: URL] = [:]
        if let url = URLNormalizer.graphQLEndpoint(lanURL) { result[.lan] = url }
        if let url = URLNormalizer.graphQLEndpoint(wanURL) { result[.wan] = url }
        return result
    }

    var preferredSlot: AddrSlot {
        endpoints[.lan] != nil ? .lan : .wan
    }

    /// 图片基址：内网优先、回退外网。
    /// 注意这是配置里的首选地址，不是运行期换槽后的生效槽位；Flutter 版同样
    /// 不跟随选路（没有双侧测速），原生版保持一致。
    var imageBaseURL: String {
        URLNormalizer.base(lanURL.isEmpty ? wanURL : lanURL)
    }

    static func makeDefault(name: String = "我的服务器") -> ServerProfile {
        ServerProfile(name: name, lanURL: "", wanURL: "")
    }
}

enum AddrSlot: String, Codable, Sendable, CaseIterable {
    case lan
    case wan

    var label: String {
        switch self {
        case .lan: return "内网"
        case .wan: return "外网"
        }
    }
}

/// 外观模式，rawValue 与 Flutter 版 UserDefaults 里的取值保持一致，便于两版对照。
enum Appearance: String, Codable, Sendable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
