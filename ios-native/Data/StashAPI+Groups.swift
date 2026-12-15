import Foundation

/// 集合详情与编辑（FindGroup / GroupUpdate）。
///
/// 集合没有删除入口：Flutter 版只做新建与编辑（`group_detail_page.dart`
/// 也没有删除按钮），这里保持一致，避免出现两版行为不一致的写回。
extension StashAPI {
    /// 与 Flutter 的 `_groupFields` 逐字段一致。
    static let groupFields = """
        id name date rating100 duration director synopsis aliases urls
        front_image_path scene_count studio { id name } tags { id name }
        """

    func group(id: String) async throws -> SceneGroup? {
        let document = """
            query FindGroup($id: ID!) { findGroup(id: $id) { \(Self.groupFields) } }
            """
        let payload: GroupDetailPayload = try await request(
            document,
            variables: ["id": .string(id)]
        )
        return payload.findGroup
    }

    /// 编辑集合。调用方传入完整字段集（与 Flutter 的 `updateGroup` 一致）；
    /// 显式传 `null` / 空数组即清空。
    func updateGroup(id: String, fields: [String: JSONValue]) async throws {
        guard !fields.isEmpty else { return }
        let document = """
            mutation GroupUpdate($input: GroupUpdateInput!) {
              groupUpdate(input: $input) { id }
            }
            """
        var input = fields
        input["id"] = .string(id)
        let payload: GroupUpdatePayload = try await request(
            document,
            variables: ["input": .object(input)]
        )
        guard payload.groupUpdate?.id?.isEmpty == false else {
            throw StashError.server("groupUpdate 未返回结果")
        }
    }

    private struct GroupDetailPayload: Decodable, Sendable {
        let findGroup: SceneGroup?
    }

    private struct GroupUpdatePayload: Decodable, Sendable {
        struct Item: Decodable, Sendable { let id: String? }
        let groupUpdate: Item?
    }
}
