import Foundation

/// 削刮器包与插件（Stash 包系统）。
///
/// 只做包与插件的查看 / 安装 / 重载，客户端不实现任何削刮逻辑：
/// - `installedPackages` / `availablePackages` 的字段按 introspection 裁剪，
///   兼容 0.31 合并后的 `Package` 与更早的 `InstalledPackage` / `AvailablePackage`；
/// - `installPackages` 是异步任务，返回 job id，由调用方轮询 `findJob`；
/// - 装完调 `reloadScrapers`，新刮削器不用重启容器即可出现在源列表里。
extension StashAPI {
    /// 包对象想取的字段（0.31 的 `Package` 只有前四个 + requires）。
    static let packageWantFields = [
        "package_id", "name", "version", "date", "sourceURL",
        "requires", "author", "synopsis", "url"
    ]
    /// introspection 完全不可用时的兜底选择集。
    static let packageMinFields = "package_id name version sourceURL"

    /// 已装 / 可装包的类型名候选（0.31 起合并为 `Package`）。
    static let packageInstalledTypes = ["Package", "InstalledPackage"]
    static let packageAvailableTypes = ["Package", "AvailablePackage"]

    // MARK: - 插件

    /// 已安装插件列表。`settings` / `tasks` / `hooks` 在旧版本可能缺失：
    /// 整条查询失败时退回精简字段，至少把名称与启停状态显示出来。
    func plugins() async throws -> [StashPlugin] {
        let full = """
            query {
              plugins {
                id name description url version enabled
                tasks { name } hooks { name }
                settings { name display_name type }
              }
            }
            """
        do {
            let payload: PluginsPayload = try await request(full, timeout: 15)
            return payload.plugins ?? []
        } catch {
            let lite = """
                query { plugins { id name description url version enabled } }
                """
            let payload: PluginsPayload = try await request(lite, timeout: 15)
            return payload.plugins ?? []
        }
    }

    // MARK: - 包索引源

    /// 服务端已配置的包索引源。老版本没有该字段时返回空数组（不视为错误）。
    func scraperPackageSources() async -> [PackageSource] {
        let document = """
            query { configuration { general { scraperPackageSources { name url local_path } } } }
            """
        let payload: PackageSourcesPayload? = try? await request(document, timeout: 20)
        return payload?.configuration?.general?.scraperPackageSources ?? []
    }

    // MARK: - 包类型探测

    /// `PackageType` 枚举里代表「削刮器」的值。0.31 是 `Scraper`，
    /// 其它版本见过 `SCRAPER` / `SCRAPERS`，传错整条查询直接报错。
    func packageTypeScraper() async -> String {
        if let cached = packageTypeCache { return cached }
        var value = "Scraper"
        let document = #"query { __type(name: "PackageType") { enumValues { name } } }"#
        let payload: EnumValuesPayload? = try? await request(document)
        let names = (payload?.__type?.enumValues ?? []).compactMap(\.name).filter { !$0.isEmpty }
        if let exact = names.first(where: { $0.lowercased() == "scraper" }) {
            value = exact
        } else if let prefixed = names.first(where: { $0.lowercased().hasPrefix("scraper") }) {
            value = prefixed
        }
        packageTypeCache = value
        return value
    }

    /// 对象类型的字段名 → 「种类:类型名」（如 `SCALAR:String`、`OBJECT:Package`）。
    /// introspection 不可用时返回空 Map。按实例缓存，换档案自然失效。
    func typeFields(_ typeName: String) async -> [String: String] {
        if let cached = typeFieldCache[typeName] { return cached }
        let document = """
            query { __type(name: "\(typeName)") { fields {
              name type { kind name ofType { kind name ofType { kind name ofType { kind name } } } }
            } } }
            """
        var out: [String: String] = [:]
        let payload: TypeShapePayload? = try? await request(document)
        for field in payload?.__type?.fields ?? [] {
            guard let name = field.name, !name.isEmpty else { continue }
            out[name] = Self.unwrapType(field.type)
        }
        typeFieldCache[typeName] = out
        return out
    }

    /// 逐层剥开 NON_NULL / LIST 包装，取最终的「种类:类型名」。
    static func unwrapType(_ reference: TypeShapePayload.TypeRef?) -> String {
        guard let reference else { return "" }
        if let name = reference.name, !name.isEmpty {
            return "\(reference.kind ?? ""):\(name)"
        }
        guard let level1 = reference.ofType else { return "" }
        if let name = level1.name, !name.isEmpty {
            return "\(level1.kind ?? ""):\(name)"
        }
        guard let level2 = level1.ofType else { return "" }
        if let name = level2.name, !name.isEmpty {
            return "\(level2.kind ?? ""):\(name)"
        }
        guard let level3 = level2.ofType else { return "" }
        if let name = level3.name, !name.isEmpty {
            return "\(level3.kind ?? ""):\(name)"
        }
        return ""
    }

    /// 按服务器实际字段拼包列表的选择集。`requires` 在 0.31 是 `[Package!]!`
    /// （更早是字符串数组），必须按类型种类决定是否下钻。
    func packageSelection(candidates: [String]) async -> String {
        for typeName in candidates {
            let have = await typeFields(typeName)
            if have.isEmpty { continue }
            var parts: [String] = []
            for field in Self.packageWantFields {
                guard let kind = have[field], !kind.isEmpty else { continue }
                guard kind.hasPrefix("OBJECT:") else {
                    parts.append(field)
                    continue
                }
                let nested = String(kind.dropFirst("OBJECT:".count))
                let subFields = await typeFields(nested)
                let selected = ["package_id", "name", "version"].filter { subFields[$0] != nil }
                if !selected.isEmpty {
                    parts.append("\(field) { \(selected.joined(separator: " ")) }")
                }
            }
            if !parts.isEmpty { return parts.joined(separator: " ") }
        }
        return Self.packageMinFields
    }

    // MARK: - 包列表

    /// 服务器上已安装的削刮器包。
    func installedPackages() async throws -> [ScraperPackage] {
        let selection = await packageSelection(candidates: Self.packageInstalledTypes)
        let type = await packageTypeScraper()
        let document = """
            query InstalledPkgs($t: PackageType!) {
              installedPackages(type: $t) { \(selection) }
            }
            """
        let payload: InstalledPackagesPayload = try await request(
            document,
            variables: ["t": .string(type)],
            timeout: 20
        )
        return payload.installedPackages ?? []
    }

    /// 某个索引源上可安装的包。`source` 必须是完整的 `index.yml` URL——
    /// 传本地路径会让服务器报 `unsupported protocol scheme`。
    func availablePackages(source: String) async throws -> [ScraperPackage] {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let selection = await packageSelection(candidates: Self.packageAvailableTypes)
        let type = await packageTypeScraper()
        let document = """
            query AvailablePkgs($t: PackageType!, $s: String!) {
              availablePackages(type: $t, source: $s) { \(selection) }
            }
            """
        let payload: AvailablePackagesPayload = try await request(
            document,
            variables: ["t": .string(type), "s": .string(trimmed)],
            timeout: 60
        )
        return payload.availablePackages ?? []
    }

    // MARK: - 安装

    /// 安装（或重装以更新）削刮器包，返回后台任务 id（可能为空）。
    /// `specs` 为空是「什么都不装」，不是「装全部」。
    func installPackages(_ specs: [PackageInstallSpec]) async throws -> String {
        let valid = specs.filter { !$0.id.isEmpty }
        guard !valid.isEmpty else { return "" }

        let mutations = await mutationFields()
        guard TaskCapabilities.canUse(["installPackages"], fields: mutations) else {
            throw StashError.notImplemented("安装削刮器包（installPackages）")
        }
        let fields = await inputFields("PackageSpecInput")
        let key: String
        if fields.contains("source_url") {
            key = "source_url"
        } else if fields.contains("sourceURL") || fields.isEmpty {
            key = "sourceURL"
        } else {
            key = ""
        }
        let type = await packageTypeScraper()
        let packages: [JSONValue] = valid.map { spec in
            var object: [String: JSONValue] = ["id": .string(spec.id)]
            if !key.isEmpty, !spec.source.isEmpty {
                object[key] = .string(spec.source)
            }
            return .object(object)
        }
        let document = """
            mutation InstallPkgs($t: PackageType!, $p: [PackageSpecInput!]!) {
              installPackages(type: $t, packages: $p)
            }
            """
        let payload: InstallPackagesPayload = try await request(
            document,
            variables: ["t": .string(type), "p": .array(packages)],
            timeout: 30
        )
        return payload.installPackages ?? ""
    }

    /// 让服务器重新加载削刮器：装完包不必重启容器，新刮削器即进缓存。
    func reloadScrapers() async throws {
        let mutations = await mutationFields()
        guard TaskCapabilities.canUse(["reloadScrapers"], fields: mutations) else {
            throw StashError.notImplemented("重新加载削刮器（reloadScrapers）")
        }
        try await performMutation(
            GraphQLRequest(document: "mutation { reloadScrapers }"),
            timeout: 30
        )
    }

    // MARK: - 解码

    private struct PluginsPayload: Decodable, Sendable {
        let plugins: [StashPlugin]?
    }

    private struct PackageSourcesPayload: Decodable, Sendable {
        struct Configuration: Decodable, Sendable {
            struct General: Decodable, Sendable {
                let scraperPackageSources: [PackageSource]?
            }
            let general: General?
        }
        let configuration: Configuration?
    }

    private struct EnumValuesPayload: Decodable, Sendable {
        struct Info: Decodable, Sendable {
            struct Value: Decodable, Sendable { let name: String? }
            let enumValues: [Value]?
        }
        let __type: Info?
    }

    /// introspection 的类型签名，按固定四层下钻：
    /// `[Package!]!` 这类包装会连续出现 NON_NULL → LIST → NON_NULL → OBJECT。
    struct TypeShapePayload: Decodable, Sendable {
        struct TypeRef: Decodable, Sendable {
            let kind: String?
            let name: String?
            let ofType: Level1?
        }
        struct Level1: Decodable, Sendable {
            let kind: String?
            let name: String?
            let ofType: Level2?
        }
        struct Level2: Decodable, Sendable {
            let kind: String?
            let name: String?
            let ofType: Level3?
        }
        struct Level3: Decodable, Sendable {
            let kind: String?
            let name: String?
        }
        struct Field: Decodable, Sendable {
            let name: String?
            let type: TypeRef?
        }
        struct Info: Decodable, Sendable { let fields: [Field]? }
        let __type: Info?
    }

    private struct InstalledPackagesPayload: Decodable, Sendable {
        let installedPackages: [ScraperPackage]?
    }

    private struct AvailablePackagesPayload: Decodable, Sendable {
        let availablePackages: [ScraperPackage]?
    }

    private struct InstallPackagesPayload: Decodable, Sendable {
        let installPackages: String?
    }
}
