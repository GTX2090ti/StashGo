import Foundation

/// 去重与短片合并（FindDuplicateScenes / SceneMerge / DestroyScene）。
extension StashAPI {
    /// 按 phash 距离（0~64，越小越严格）与时长差（秒）查找疑似重复短片。
    /// 返回服务端给的分组，原样保留每组的顺序。
    func findDuplicateScenes(distance: Int = 16, durationDiff: Double = 15) async throws -> [[Scene]] {
        let document = """
            query FindDuplicateScenes($distance: Int, $duration_diff: Float) {
              findDuplicateScenes(distance: $distance, duration_diff: $duration_diff) {
                \(Self.sceneCardFields)
              }
            }
            """
        let payload: DuplicateScenesPayload = try await request(
            document,
            variables: [
                "distance": .int(distance),
                "duration_diff": .double(durationDiff)
            ],
            timeout: 120
        )
        return (payload.findDuplicateScenes ?? []).map { group in
            group.compactMap { $0 }
        }
    }

    /// 短片合并：源短片的文件挂到目标，播放与 O 记录一并合并，源条目删除。
    /// 与 Flutter 的 `mergeScenes` 同参数（play_history / o_history 恒为 true）。
    func mergeScenes(sources: [String], destination: String) async throws {
        guard !sources.isEmpty else { return }
        let document = """
            mutation SceneMerge($input: SceneMergeInput!) {
              sceneMerge(input: $input) { id }
            }
            """
        let payload: SceneMergePayload = try await request(
            document,
            variables: ["input": .object([
                "source": .array(sources.map { .string($0) }),
                "destination": .string(destination),
                "play_history": .bool(true),
                "o_history": .bool(true)
            ])]
        )
        guard payload.sceneMerge?.id?.isEmpty == false else {
            throw StashError.server("sceneMerge 未返回结果")
        }
    }

    /// 删除短片。0.31+ mutation 名为 `sceneDestroy`，兼容旧版 `destroyScene`。
    /// 默认只移除库内记录，不动磁盘文件。
    func deleteScene(
        id: String,
        deleteFile: Bool = false,
        deleteGenerated: Bool = false
    ) async throws {
        let fields = await mutationFields()
        let mutation = fields.contains("sceneDestroy") ? "sceneDestroy" : "destroyScene"
        let document = """
            mutation DestroyScene($id: ID!, $delete_file: Boolean, $delete_generated: Boolean) {
              \(mutation)(input: { id: $id, delete_file: $delete_file, delete_generated: $delete_generated })
            }
            """
        let payload: DestroyScenePayload = try await request(
            document,
            variables: [
                "id": .string(id),
                "delete_file": .bool(deleteFile),
                "delete_generated": .bool(deleteGenerated)
            ]
        )
        let result = mutation == "sceneDestroy" ? payload.sceneDestroy : payload.destroyScene
        guard result != nil else {
            throw StashError.server("\(mutation) 未返回结果")
        }
    }

    private struct DuplicateScenesPayload: Decodable, Sendable {
        let findDuplicateScenes: [[Scene?]]?
    }

    private struct SceneMergePayload: Decodable, Sendable {
        struct Merged: Decodable, Sendable { let id: String? }
        let sceneMerge: Merged?
    }

    private struct DestroyScenePayload: Decodable, Sendable {
        let sceneDestroy: Bool?
        let destroyScene: Bool?
    }
}
