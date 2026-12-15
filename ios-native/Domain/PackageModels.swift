import Foundation

/// 削刮器包：Stash 包系统里 `InstalledPackage` 与 `AvailablePackage` 形状基本一致，
/// 共用一个模型。`sourceURL` 是安装时回传给 `installPackages` 的索引地址。
///
/// 选择集按 introspection 裁剪（字段可能只有 `package_id/name/version/sourceURL`），
/// 所以除 `package_id` 外全部按缺失容错。
struct ScraperPackage: Decodable, Sendable, Identifiable, Equatable {
    let packageID: String
    let name: String
    let version: String
    let date: String
    let sourceURL: String
    let requires: [String]
    let author: String
    let synopsis: String
    let url: String

    init(
        packageID: String = "",
        name: String = "",
        version: String = "",
        date: String = "",
        sourceURL: String = "",
        requires: [String] = [],
        author: String = "",
        synopsis: String = "",
        url: String = ""
    ) {
        self.packageID = packageID
        self.name = name
        self.version = version
        self.date = date
        self.sourceURL = sourceURL
        self.requires = requires
        self.author = author
        self.synopsis = synopsis
        self.url = url
    }

    private enum CodingKeys: String, CodingKey {
        case packageID = "package_id"
        case name, version, date, sourceURL, requires, author, synopsis, url
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let pid = (try? c.decode(String.self, forKey: .packageID)) ?? ""
        let nm = (try? c.decode(String.self, forKey: .name)) ?? ""
        // 依赖项在部分版本里只有 name（值就是包 id），两者互为回退。
        packageID = pid.isEmpty ? nm : pid
        name = nm
        version = (try? c.decode(String.self, forKey: .version)) ?? ""
        date = (try? c.decode(String.self, forKey: .date)) ?? ""
        sourceURL = (try? c.decode(String.self, forKey: .sourceURL)) ?? ""
        requires = (try? c.decodeIfPresent([PackageRequirement].self, forKey: .requires))?
            .compactMap(\.identifier) ?? []
        author = (try? c.decode(String.self, forKey: .author)) ?? ""
        synopsis = (try? c.decode(String.self, forKey: .synopsis)) ?? ""
        url = (try? c.decode(String.self, forKey: .url)) ?? ""
    }

    /// 列表展示名：没有 name 时退回包 id（Flutter 的 `display`）。
    var display: String {
        name.isEmpty ? packageID : name
    }

    /// 列表 id：与 Flutter 的去重键一致（包 id 优先，缺 id 时用 name）。
    var id: String {
        packageID.isEmpty ? name : packageID
    }

    /// 搜索与依赖匹配用的键：统一小写。
    var matchKey: String {
        packageID.lowercased()
    }

    /// 元信息行：包 id · v版本 · 日期 · 作者（与 Flutter 的 `_meta` 拼接顺序一致）。
    var metaLine: String {
        var parts: [String] = []
        if !packageID.isEmpty, display != packageID { parts.append(packageID) }
        if !version.isEmpty, display != version { parts.append("v\(version)") }
        if !date.isEmpty { parts.append(date) }
        if !author.isEmpty { parts.append(author) }
        return parts.joined(separator: " · ")
    }
}

/// 依赖项：0.31 是对象（`{ package_id name version }`），更早版本是字符串数组。
private struct PackageRequirement: Decodable, Sendable {
    let identifier: String?

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let value = try? single.decode(String.self) {
            identifier = value.isEmpty ? nil : value
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let name = (try? c.decode(String.self, forKey: .name)) ?? ""
        let pid = (try? c.decode(String.self, forKey: .packageID)) ?? ""
        let picked = name.isEmpty ? pid : name
        identifier = picked.isEmpty ? nil : picked
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case packageID = "package_id"
    }
}

/// 服务端配置的包索引源（设置 → Metadata Providers → Scraper packages）。
struct PackageSource: Decodable, Sendable, Equatable, Identifiable {
    let name: String
    let url: String
    let localPath: String

    init(name: String = "", url: String = "", localPath: String = "") {
        self.name = name
        self.url = url
        self.localPath = localPath
    }

    private enum CodingKeys: String, CodingKey {
        case name, url
        case localPath = "local_path"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        url = (try? c.decode(String.self, forKey: .url)) ?? ""
        localPath = (try? c.decode(String.self, forKey: .localPath)) ?? ""
    }

    var id: String { url.isEmpty ? (localPath.isEmpty ? name : localPath) : url }

    var displayName: String {
        if !name.isEmpty { return name }
        return localPath.isEmpty ? url : localPath
    }
}

/// 安装参数：包 id + 索引地址。
/// `PackageSpecInput.sourceURL` 是非空字段，包对象没带 `sourceURL` 时用当前索引地址补。
struct PackageInstallSpec: Sendable, Equatable {
    let id: String
    let source: String

    init(id: String, source: String = "") {
        self.id = id
        self.source = source
    }
}

/// 已安装插件（GraphQL `Plugin`）。只读展示：启停要改服务端 config 并重启，
/// 与 Flutter 版一致不在移动端处理。
struct StashPlugin: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let name: String
    let description: String
    let url: String
    let version: String
    let enabled: Bool
    let taskNames: [String]
    let hookNames: [String]
    let settings: [PluginSetting]

    init(
        id: String,
        name: String = "",
        description: String = "",
        url: String = "",
        version: String = "",
        enabled: Bool = false,
        taskNames: [String] = [],
        hookNames: [String] = [],
        settings: [PluginSetting] = []
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.url = url
        self.version = version
        self.enabled = enabled
        self.taskNames = taskNames
        self.hookNames = hookNames
        self.settings = settings
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, description, url, version, enabled, tasks, hooks, settings
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? ""
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        description = (try? c.decode(String.self, forKey: .description)) ?? ""
        url = (try? c.decode(String.self, forKey: .url)) ?? ""
        version = (try? c.decode(String.self, forKey: .version)) ?? ""
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? false
        taskNames = Self.names(at: .tasks, in: c)
        hookNames = Self.names(at: .hooks, in: c)
        settings = (try? c.decodeIfPresent([PluginSetting].self, forKey: .settings)) ?? []
    }

    var displayName: String {
        if !name.isEmpty { return name }
        return id.isEmpty ? "(未命名)" : id
    }

    private static func names(
        at key: CodingKeys,
        in container: KeyedDecodingContainer<CodingKeys>
    ) -> [String] {
        struct Named: Decodable { let name: String? }
        let list = (try? container.decodeIfPresent([Named].self, forKey: key)) ?? []
        return list.compactMap(\.name).filter { !$0.isEmpty }
    }
}

/// 插件设置项（`PluginSettings`），列表只用来显示条数与名称。
struct PluginSetting: Decodable, Sendable, Equatable, Identifiable {
    let name: String
    let displayName: String
    let type: String

    private enum CodingKeys: String, CodingKey {
        case name
        case displayName = "display_name"
        case type
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        displayName = (try? c.decode(String.self, forKey: .displayName)) ?? ""
        type = (try? c.decode(String.self, forKey: .type)) ?? ""
    }

    var id: String { name }

    var label: String {
        displayName.isEmpty ? name : displayName
    }
}
