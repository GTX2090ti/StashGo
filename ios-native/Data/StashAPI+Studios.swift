import Foundation

/// 工作室详情、编辑、新建与删除（FindStudio / UpdateStudio /
/// CreateStudio / DestroyStudio）。
extension StashAPI {
    /// 详情标量字段（Stash 0.31）。与 Flutter 的 `_studioWantFields` 一致，
    /// 按 introspection 裁剪后再拼 `parent_studio` / `child_studios` / `tags`。
    static let studioWantFields = [
        "id",
        "name",
        "image_path",
        "rating100",
        "scene_count",
        "image_count",
        "performer_count",
        "favorite",
        "details",
        "urls",
        "aliases",
        "ignore_auto_tag",
        "created_at",
        "updated_at"
    ]

    func studio(id: String) async throws -> Studio? {
        let have = await objectFields("Studio")
        let fields = have.isEmpty
            ? Self.studioWantFields
            : Self.studioWantFields.filter { have.contains($0) }
        let tagsField = have.isEmpty || have.contains("tags") ? "tags { id name }" : ""
        let selection = ([
            fields.joined(separator: " "),
            "parent_studio { id name }",
            "child_studios { id name image_path }",
            tagsField
        ].filter { !$0.isEmpty }).joined(separator: " ")
        let document = """
            query FindStudio($id: ID!) {
              findStudio(id: $id) { \(selection) }
            }
            """
        let payload: StudioDetailPayload = try await request(
            document,
            variables: ["id": .string(id)]
        )
        return payload.findStudio
    }

    /// 工作室编辑。`fields` 是差异字段；清空上级工作室要传 `parent_id: null`。
    func updateStudio(id: String, fields: [String: JSONValue]) async throws {
        guard !fields.isEmpty else { return }
        let document = """
            mutation UpdateStudio($input: StudioUpdateInput!) {
              studioUpdate(input: $input) { id }
            }
            """
        var input = fields
        input["id"] = .string(id)
        let payload: StudioMutationPayload = try await request(
            document,
            variables: ["input": .object(input)]
        )
        guard payload.studioUpdate?.id?.isEmpty == false else {
            throw StashError.server("studioUpdate 未返回结果")
        }
    }

    /// 删除工作室。0.31+ mutation 名为 `studioDestroy`，兼容旧版 `destroyStudio`。
    func deleteStudio(id: String) async throws {
        let fields = await mutationFields()
        let mutation = fields.contains("studioDestroy") ? "studioDestroy" : "destroyStudio"
        let document = """
            mutation DestroyStudio($input: StudioDestroyInput!) {
              \(mutation)(input: $input)
            }
            """
        let payload: StudioDestroyPayload = try await request(
            document,
            variables: ["input": .object(["id": .string(id)])]
        )
        let result = mutation == "studioDestroy" ? payload.studioDestroy : payload.destroyStudio
        guard result != nil else {
            throw StashError.server("\(mutation) 未返回结果")
        }
    }

    private struct StudioDetailPayload: Decodable, Sendable {
        let findStudio: Studio?
    }

    private struct StudioMutationPayload: Decodable, Sendable {
        struct Item: Decodable, Sendable { let id: String? }
        let studioUpdate: Item?
    }

    private struct StudioDestroyPayload: Decodable, Sendable {
        let studioDestroy: Bool?
        let destroyStudio: Bool?
    }
}
