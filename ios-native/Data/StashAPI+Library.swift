import Foundation

/// 资料库查询与轻量写回：筛选选项、演员 / 工作室 / 标签 / 集合、集合成员关系、
/// 以及编辑页「新建同名实体」需要的创建接口。
extension StashAPI {
    // MARK: - 筛选选项

    /// 三份选项合并成单个 GraphQL 请求：省掉三次握手与排队（标签量往往上万）。
    func allFilterOptions() async throws -> FilterOptions {
        let document = """
            query {
              allStudios { id name }
              allPerformers { id name }
              allTags { id name }
            }
            """
        let payload: FilterOptionsPayload = try await request(document, timeout: 20)
        return FilterOptions(
            studios: payload.allStudios ?? [],
            performers: payload.allPerformers ?? [],
            tags: payload.allTags ?? []
        )
    }

    // MARK: - 演员 / 标签 / 工作室

    func findPerformers(
        page: Int = 1,
        perPage: Int = 50,
        q: String? = nil,
        sort: String = "name",
        direction: String = "ASC"
    ) async throws -> FindResult<Performer> {
        let document = """
            query FindPerformers($filter: FindFilterType!) {
              findPerformers(filter: $filter) {
                count
                performers { id name disambiguation image_path birthdate country rating100 scene_count favorite tags { id name } }
              }
            }
            """
        let payload: PerformersPayload = try await request(
            document,
            variables: ["filter": .object(Self.findFilter(page: page, perPage: perPage, q: q, sort: sort, direction: direction))]
        )
        let result = payload.findPerformers
        return FindResult(count: result?.count ?? 0, items: result?.performers ?? [])
    }

    func findTags(q: String, perPage: Int = 50) async throws -> [Tag] {
        let document = """
            query FindTags($filter: FindFilterType!) {
              findTags(filter: $filter) { count tags { id name } }
            }
            """
        let payload: TagsPayload = try await request(
            document,
            variables: ["filter": .object(Self.findFilter(page: 1, perPage: perPage, q: q, sort: "name", direction: "ASC"))]
        )
        return payload.findTags?.tags ?? []
    }

    /// 按名称精确查标签（0.31.1 不允许重名，新建前先查重）。失败返回空。
    func findTagsByName(_ name: String) async -> [Tag] {
        let document = """
            query FindTagByName($n: String!) {
              findTags(tag_filter: { name: { value: $n, modifier: EQUALS } },
                       filter: { per_page: 5 }) { count tags { id name } }
            }
            """
        do {
            let payload: TagsPayload = try await request(document, variables: ["n": .string(name)])
            return payload.findTags?.tags ?? []
        } catch {
            return []
        }
    }

    func findStudios(
        page: Int = 1,
        perPage: Int = 50,
        q: String? = nil,
        sort: String = "name",
        direction: String = "ASC"
    ) async throws -> FindResult<Studio> {
        let document = """
            query FindStudios($filter: FindFilterType!) {
              findStudios(filter: $filter) {
                count
                studios { id name image_path rating100 scene_count favorite }
              }
            }
            """
        let payload: StudiosPayload = try await request(
            document,
            variables: ["filter": .object(Self.findFilter(page: page, perPage: perPage, q: q, sort: sort, direction: direction))]
        )
        let result = payload.findStudios
        return FindResult(count: result?.count ?? 0, items: result?.studios ?? [])
    }

    /// 按名称精确查工作室（新建前先查重）。失败返回空。
    func findStudiosByName(_ name: String) async -> [Studio] {
        let document = """
            query FindStudioByName($n: String!) {
              findStudios(studio_filter: { name: { value: $n, modifier: EQUALS } },
                          filter: { per_page: 5 }) { count studios { id name } }
            }
            """
        do {
            let payload: StudiosPayload = try await request(document, variables: ["n": .string(name)])
            return payload.findStudios?.studios ?? []
        } catch {
            return []
        }
    }

    // MARK: - 集合

    func findGroups(
        page: Int = 1,
        perPage: Int = 500,
        q: String? = nil,
        sort: String = "name",
        direction: String = "ASC"
    ) async throws -> FindResult<SceneGroup> {
        let document = """
            query FindGroups($filter: FindFilterType!) {
              findGroups(filter: $filter) {
                count
                groups { id name front_image_path scene_count }
              }
            }
            """
        let payload: GroupsPayload = try await request(
            document,
            variables: ["filter": .object(Self.findFilter(page: page, perPage: perPage, q: q, sort: sort, direction: direction))]
        )
        let result = payload.findGroups
        return FindResult(count: result?.count ?? 0, items: result?.groups ?? [])
    }

    /// 短片的集合成员关系。集合成员存在短片侧，编辑保存时必须带上原有集合，
    /// 否则服务端会把它们当成删除。
    ///
    /// 返回的字典**包含没有集合的短片**（值为空数组），调用方用它区分
    /// 「确实没有集合」与「这次没查到」。
    func sceneGroups(sceneIDs: [String]) async throws -> [String: [SceneGroupLink]] {
        guard !sceneIDs.isEmpty else { return [:] }
        let document = """
            query SceneGroups($ids: [ID!]!) {
              findScenes(ids: $ids) {
                scenes { id groups { scene_index group { id } } }
              }
            }
            """
        let payload: SceneGroupsPayload = try await request(
            document,
            variables: ["ids": .array(sceneIDs.map { .string($0) })]
        )
        var result: [String: [SceneGroupLink]] = [:]
        for scene in payload.findScenes?.scenes ?? [] {
            guard let sceneID = scene.id, !sceneID.isEmpty else { continue }
            result[sceneID] = scene.groups?.compactMap { membership in
                guard !membership.groupID.isEmpty else { return nil }
                return SceneGroupLink(groupID: membership.groupID, sceneIndex: membership.sceneIndex)
            } ?? []
        }
        return result
    }

    // MARK: - 创建（重名先复用）

    func createTag(name: String) async throws -> String {
        let fields = await mutationFields()
        let mutation = fields.contains("tagCreate") ? "tagCreate" : "createTag"
        let document = """
            mutation CreateTag($input: TagCreateInput!) { \(mutation)(input: $input) { id } }
            """
        let payload: CreatedPayload = try await request(document, variables: ["input": .object(["name": .string(name)])])
        guard let id = payload.created?.id, !id.isEmpty else {
            throw StashError.server("\(mutation) 未返回 id")
        }
        return id
    }

    /// 新建工作室。`extra` 与 Flutter 的 `createStudio(name, extra)` 对齐：
    /// 资料库的新建表单会带上别名 / 链接 / 评分 / 上级工作室等字段。
    func createStudio(name: String, extra: [String: JSONValue] = [:]) async throws -> String {
        let fields = await mutationFields()
        let mutation = fields.contains("studioCreate") ? "studioCreate" : "createStudio"
        let document = """
            mutation CreateStudio($input: StudioCreateInput!) { \(mutation)(input: $input) { id } }
            """
        var input: [String: JSONValue] = ["name": .string(name)]
        for (key, value) in extra { input[key] = value }
        let payload: CreatedPayload = try await request(document, variables: ["input": .object(input)])
        guard let id = payload.created?.id, !id.isEmpty else {
            throw StashError.server("\(mutation) 未返回 id")
        }
        return id
    }

    /// 新建集合。成员短片不在创建时指定，需从短片侧写入。
    func createGroup(name: String, extra: [String: JSONValue] = [:]) async throws -> SceneGroup {
        let document = """
            mutation GroupCreate($input: GroupCreateInput!) {
              groupCreate(input: $input) { id name }
            }
            """
        var input: [String: JSONValue] = ["name": .string(name)]
        for (key, value) in extra { input[key] = value }
        let payload: GroupCreatedPayload = try await request(
            document,
            variables: ["input": .object(input)]
        )
        guard let group = payload.groupCreate else {
            throw StashError.server("groupCreate 未返回结果")
        }
        return group
    }

    // MARK: - 内部

    static func findFilter(
        page: Int,
        perPage: Int,
        q: String?,
        sort: String,
        direction: String
    ) -> [String: JSONValue] {
        var filter: [String: JSONValue] = [
            "page": .int(page),
            "per_page": .int(perPage),
            "sort": .string(sort),
            "direction": .string(direction)
        ]
        let trimmed = q?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty { filter["q"] = .string(trimmed) }
        return filter
    }

    private struct FilterOptionsPayload: Decodable, Sendable {
        let allStudios: [Studio]?
        let allPerformers: [Performer]?
        let allTags: [Tag]?
    }

    private struct PerformersPayload: Decodable, Sendable {
        struct Page: Decodable, Sendable {
            let count: Int?
            let performers: [Performer]?
        }
        let findPerformers: Page?
    }

    private struct StudiosPayload: Decodable, Sendable {
        struct Page: Decodable, Sendable {
            let count: Int?
            let studios: [Studio]?
        }
        let findStudios: Page?
    }

    private struct TagsPayload: Decodable, Sendable {
        struct Page: Decodable, Sendable {
            let count: Int?
            let tags: [Tag]?
        }
        let findTags: Page?
    }

    private struct GroupsPayload: Decodable, Sendable {
        struct Page: Decodable, Sendable {
            let count: Int?
            let groups: [SceneGroup]?
        }
        let findGroups: Page?
    }

    private struct SceneGroupsPayload: Decodable, Sendable {
        struct Page: Decodable, Sendable {
            struct Item: Decodable, Sendable {
                let id: String?
                let groups: [SceneGroupMembership]?
            }
            let scenes: [Item]?
        }
        let findScenes: Page?
    }

    /// `tagCreate` / `studioCreate` 的返回壳：字段名随 mutation 变化，这里两种都解。
    private struct CreatedPayload: Decodable, Sendable {
        struct Created: Decodable, Sendable { let id: String? }
        let tagCreate: Created?
        let createTag: Created?
        let studioCreate: Created?
        let createStudio: Created?

        var created: Created? { tagCreate ?? createTag ?? studioCreate ?? createStudio }
    }

    private struct GroupCreatedPayload: Decodable, Sendable {
        let groupCreate: SceneGroup?
    }
}
