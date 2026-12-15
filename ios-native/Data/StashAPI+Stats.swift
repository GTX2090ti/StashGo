import Foundation

/// 媒体库统计：一次 `stats` query，字段与 Flutter 的 `stats()` 完全相同。
///
/// 超时 20 秒：旧版服务器在超大库上统计偏慢，10 秒会误判失败。
extension StashAPI {
    static let statsTimeout: TimeInterval = 20

    /// 与 Flutter 的 `stats()` 一字不差：旧版服务器没有 `group_count` 时整条查询会报错，
    /// 与 Flutter 表现一致（不是这里静默裁剪）。
    static let statsDocument = """
        query {
          stats {
            scene_count scenes_size scenes_duration
            image_count images_size gallery_count performer_count studio_count
            group_count movie_count tag_count total_o_count total_play_duration
            total_play_count scenes_played
          }
        }
        """

    func stats() async throws -> LibraryStats {
        let payload: StatsPayload = try await request(
            Self.statsDocument,
            timeout: Self.statsTimeout
        )
        return payload.stats ?? LibraryStats()
    }

    private struct StatsPayload: Decodable, Sendable {
        let stats: LibraryStats?
    }
}
