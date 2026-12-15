import Foundation

/// 演员详情、编辑、新建、删除与合并（FindPerformer / UpdatePerformer /
/// CreatePerformer / DestroyPerformer / PerformerMerge）。
extension StashAPI {
    /// 详情想要的字段（Stash 0.31.1 `Performer`）。
    ///
    /// 查询前先 introspection 裁剪：旧版服务器没有 `death_date` / `career_start`
    /// 这类后加字段，原样请求会让整条查询 422（Flutter 版踩过）。
    static let performerWantFields = [
        "id",
        "name",
        "disambiguation",
        "alias_list",
        "image_path",
        "gender",
        "birthdate",
        "death_date",
        "ethnicity",
        "country",
        "eye_color",
        "hair_color",
        "height_cm",
        "weight",
        "measurements",
        "fake_tits",
        "penis_length",
        "circumcised",
        "career_start",
        "career_end",
        "career_length",
        "tattoos",
        "piercings",
        "urls",
        "details",
        "rating100",
        "favorite",
        "ignore_auto_tag",
        "scene_count",
        "image_count",
        "gallery_count",
        "group_count",
        "o_counter",
        "created_at",
        "updated_at"
    ]

    func performer(id: String) async throws -> Performer? {
        let have = await objectFields("Performer")
        let fields = have.isEmpty
            ? Self.performerWantFields
            : Self.performerWantFields.filter { have.contains($0) }
        let tagsField = have.isEmpty || have.contains("tags") ? "tags { id name }" : ""
        let selection = ([fields.joined(separator: " "), tagsField].filter { !$0.isEmpty })
            .joined(separator: " ")
        let document = """
            query FindPerformer($id: ID!) {
              findPerformer(id: $id) { \(selection) }
            }
            """
        let payload: PerformerDetailPayload = try await request(
            document,
            variables: ["id": .string(id)]
        )
        return payload.findPerformer
    }

    /// 演员编辑。`fields` 是差异字段，空字典直接返回。
    func updatePerformer(id: String, fields: [String: JSONValue]) async throws {
        guard !fields.isEmpty else { return }
        let document = """
            mutation UpdatePerformer($input: PerformerUpdateInput!) {
              performerUpdate(input: $input) { id }
            }
            """
        var input = fields
        input["id"] = .string(id)
        let payload: PerformerMutationPayload = try await request(
            document,
            variables: ["input": .object(input)]
        )
        guard payload.performerUpdate?.id?.isEmpty == false else {
            throw StashError.server("performerUpdate 未返回结果")
        }
    }

    func createPerformer(fields: [String: JSONValue]) async throws -> String {
        let document = """
            mutation CreatePerformer($input: PerformerCreateInput!) {
              performerCreate(input: $input) { id }
            }
            """
        let payload: PerformerMutationPayload = try await request(
            document,
            variables: ["input": .object(fields)]
        )
        guard let id = payload.performerCreate?.id, !id.isEmpty else {
            throw StashError.server("performerCreate 未返回 id")
        }
        return id
    }

    /// 删除演员。0.31+ mutation 名为 `performerDestroy`，兼容旧版 `destroyPerformer`。
    func deletePerformer(id: String) async throws {
        let fields = await mutationFields()
        let mutation = fields.contains("performerDestroy") ? "performerDestroy" : "destroyPerformer"
        let document = """
            mutation DestroyPerformer($input: PerformerDestroyInput!) {
              \(mutation)(input: $input)
            }
            """
        let payload: PerformerDestroyPayload = try await request(
            document,
            variables: ["input": .object(["id": .string(id)])]
        )
        let result = mutation == "performerDestroy" ? payload.performerDestroy : payload.destroyPerformer
        guard result != nil else {
            throw StashError.server("\(mutation) 未返回结果")
        }
    }

    /// 合并演员：源演员的短片 / 标签 / 别名归并到目标，源条目删除。
    func mergePerformers(sources: [String], destination: String) async throws {
        guard !sources.isEmpty else { return }
        let document = """
            mutation PerformerMerge($input: PerformerMergeInput!) {
              performerMerge(input: $input) { id }
            }
            """
        let payload: PerformerMutationPayload = try await request(
            document,
            variables: ["input": .object([
                "source": .array(sources.map { .string($0) }),
                "destination": .string(destination)
            ])]
        )
        guard payload.performerMerge?.id?.isEmpty == false else {
            throw StashError.server("performerMerge 未返回结果")
        }
    }

    private struct PerformerDetailPayload: Decodable, Sendable {
        let findPerformer: Performer?
    }

    private struct PerformerMutationPayload: Decodable, Sendable {
        struct Item: Decodable, Sendable { let id: String? }
        let performerUpdate: Item?
        let performerCreate: Item?
        let performerMerge: Item?
    }

    private struct PerformerDestroyPayload: Decodable, Sendable {
        let performerDestroy: Bool?
        let destroyPerformer: Bool?
    }
}
