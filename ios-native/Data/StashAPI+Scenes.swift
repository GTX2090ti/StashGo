import Foundation

/// 短片查询与写回（FindScenes / FindScene / UpdateScene / BulkSceneUpdate /
/// SceneAddPlay / SceneResetPlayCount）。
extension StashAPI {
    /// 列表卡片字段：只取列表真正渲染的。
    ///
    /// 与 Flutter 的 `_sceneCardFields` 逐字段对齐，包括：
    /// - `captions` 必须取 `caption_type`（列表「有无字幕」徽标依赖它）；
    /// - `files` 只要 `height`（分辨率角标）与 `duration`（时长）。
    /// 详情走 `scene(id:)` 单独取全量，不依赖这里。
    static let sceneCardFields = """
        id title date created_at rating100 o_counter play_count organized
        studio { id name } performers { id name } tags { id name }
        paths { screenshot webp } files { height duration }
        captions { caption_type }
        """

    /// 详情字段：比列表多简介 / 链接 / 文件全量 / 演员出生日期。
    ///
    /// 刻意不取 `cover_image`：与 Flutter 版查询保持一致（它读取该字段但从不请求，
    /// 所以封面永远回退到 `paths.screenshot`）。要改就两版一起改，避免「视觉像、数据不同」。
    static let sceneDetailFields = """
        id title details date created_at rating100 o_counter play_count organized
        urls studio { id name }
        performers { id name image_path birthdate details }
        tags { id name }
        paths { screenshot webp }
        files { id path size mod_time created_at duration height width }
        captions { caption_type }
        """

    // MARK: - 查询

    func findScenes(
        page: Int = 1,
        perPage: Int = 60,
        q: String? = nil,
        sort: String = "date",
        direction: String = "DESC",
        filter: SceneFilter? = nil
    ) async throws -> FindResult<Scene> {
        try await findScenes(
            page: page,
            perPage: perPage,
            q: q,
            sort: sort,
            direction: direction,
            sceneFilter: filter?.toJSON()
        )
    }

    /// 合并搜索的每一路都带自己的 `scene_filter`（演员 / 标签 / 工作室 id 集合），
    /// 因此这里接收原始 JSON，而不是固定的 `SceneFilter`。
    func findScenes(
        page: Int = 1,
        perPage: Int = 60,
        q: String? = nil,
        sort: String = "date",
        direction: String = "DESC",
        sceneFilter: [String: JSONValue]?
    ) async throws -> FindResult<Scene> {
        let document = """
            query FindScenes($filter: FindFilterType!, $sf: SceneFilterType) {
              findScenes(filter: $filter, scene_filter: $sf) {
                count
                scenes { \(Self.sceneCardFields) }
              }
            }
            """
        var findFilter: [String: JSONValue] = [
            "page": .int(page),
            "per_page": .int(perPage),
            "sort": .string(sort),
            "direction": .string(direction)
        ]
        if let q, !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            findFilter["q"] = .string(q.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        var variables: [String: JSONValue] = ["filter": .object(findFilter)]
        if let sceneFilter, !sceneFilter.isEmpty {
            variables["sf"] = .object(sceneFilter)
        }
        let payload: FindScenesPayload = try await request(document, variables: variables)
        guard let result = payload.findScenes else {
            return FindResult(count: 0, items: [])
        }
        return FindResult(count: result.count ?? 0, items: result.scenes ?? [])
    }

    func scene(id: String) async throws -> Scene? {
        let document = """
            query FindScene($id: ID!) {
              findScene(id: $id) { \(Self.sceneDetailFields) }
            }
            """
        let payload: FindScenePayload = try await request(document, variables: ["id": .string(id)])
        return payload.findScene
    }

    /// 只查 id：合并搜索算精确并集用（1000 条约 14KB，不带关联 JOIN）。
    func sceneIDs(
        page: Int = 1,
        perPage: Int = 1000,
        q: String? = nil,
        sort: String = "date",
        direction: String = "DESC",
        sceneFilter: [String: JSONValue]? = nil
    ) async throws -> (count: Int, ids: [String]) {
        let document = """
            query SearchIds($filter: FindFilterType!, $sf: SceneFilterType) {
              findScenes(filter: $filter, scene_filter: $sf) { count scenes { id } }
            }
            """
        var findFilter: [String: JSONValue] = [
            "page": .int(page),
            "per_page": .int(perPage),
            "sort": .string(sort),
            "direction": .string(direction)
        ]
        if let q, !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            findFilter["q"] = .string(q.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        var variables: [String: JSONValue] = ["filter": .object(findFilter)]
        if let sceneFilter, !sceneFilter.isEmpty {
            variables["sf"] = .object(sceneFilter)
        }
        let payload: SceneIDsPayload = try await request(document, variables: variables)
        let resultPage = payload.findScenes
        return (resultPage?.count ?? 0, (resultPage?.scenes ?? []).map(\.id))
    }

    // MARK: - 写回

    /// 短片编辑。`fields` 是**差异字段**，由 `SceneEditDraft.diff()` 产出；
    /// 空字典直接返回，不发请求。
    func updateScene(id: String, fields: [String: JSONValue]) async throws {
        guard !fields.isEmpty else { return }
        let document = """
            mutation UpdateScene($input: SceneUpdateInput!) {
              sceneUpdate(input: $input) { id }
            }
            """
        var input = fields
        input["id"] = .string(id)
        let payload: SceneUpdatePayload = try await request(
            document,
            variables: ["input": .object(input)]
        )
        guard payload.sceneUpdate != nil else {
            throw StashError.server("sceneUpdate 未返回结果")
        }
    }

    /// 批量写多个短片。标签 / 演员 / 集合用 BulkUpdateIds（SET / ADD / REMOVE），
    /// 其余字段（organized、rating100、studio_id）直接给值。
    ///
    /// 调用方负责按 100 个 id 分块（见 `SceneBatch.chunkSize`）。
    func bulkUpdateScenes(
        ids: [String],
        fields: [String: JSONValue],
        timeout: TimeInterval = 60
    ) async throws {
        guard !ids.isEmpty else { return }
        let document = """
            mutation BulkSceneUpdate($input: BulkSceneUpdateInput!) {
              bulkSceneUpdate(input: $input) { id }
            }
            """
        var input = fields
        input["ids"] = .array(ids.map { .string($0) })
        // 空结果集时服务端返回 null 且无错误，故不以返回值判成败，只看是否抛出。
        let _: BulkUpdatePayload = try await request(
            document,
            variables: ["input": .object(input)],
            timeout: timeout
        )
    }

    /// 标记已看一次（sceneAddPlay，省略 times 即按当前时间记一条），返回最新已看次数。
    func addPlay(sceneID: String) async throws -> Int {
        let document = """
            mutation SceneAddPlay($id: ID!) {
              sceneAddPlay(id: $id) { count }
            }
            """
        let payload: AddPlayPayload = try await request(document, variables: ["id": .string(sceneID)])
        guard let count = payload.sceneAddPlay?.count else {
            throw StashError.server("sceneAddPlay 未返回结果")
        }
        return count
    }

    /// 清零已看次数。
    func resetPlays(sceneID: String) async throws {
        let document = """
            mutation SceneResetPlayCount($id: ID!) {
              sceneResetPlayCount(id: $id)
            }
            """
        let payload: ResetPlaysPayload = try await request(document, variables: ["id": .string(sceneID)])
        guard payload.sceneResetPlayCount != nil else {
            throw StashError.server("sceneResetPlayCount 未返回结果")
        }
    }

    // MARK: - 响应壳

    private struct FindScenesPayload: Decodable, Sendable {
        struct Page: Decodable, Sendable {
            let count: Int?
            let scenes: [Scene]?
        }
        let findScenes: Page?
    }

    private struct FindScenePayload: Decodable, Sendable {
        let findScene: Scene?
    }

    private struct SceneIDsPayload: Decodable, Sendable {
        struct Page: Decodable, Sendable {
            struct IDOnly: Decodable, Sendable { let id: String }
            let count: Int?
            let scenes: [IDOnly]?
        }
        let findScenes: Page?
    }

    private struct SceneUpdatePayload: Decodable, Sendable {
        struct Updated: Decodable, Sendable { let id: String }
        let sceneUpdate: Updated?
    }

    private struct BulkUpdatePayload: Decodable, Sendable {
        struct Updated: Decodable, Sendable { let id: String }
        let bulkSceneUpdate: [Updated]?
    }

    private struct AddPlayPayload: Decodable, Sendable {
        struct Result: Decodable, Sendable { let count: Int? }
        let sceneAddPlay: Result?
    }

    private struct ResetPlaysPayload: Decodable, Sendable {
        let sceneResetPlayCount: Bool?
    }
}
