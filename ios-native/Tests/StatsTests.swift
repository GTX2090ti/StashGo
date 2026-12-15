import Foundation
import Testing
@testable import StashGo

/// M8 统计页：解码容错、分组数回退与三种格式化。
struct StatsTests {
    @Test("stats 解码：新版用 group_count，缺字段回退 movie_count")
    func decodesStats() throws {
        let json = """
            {
              "scene_count": 12,
              "scenes_size": 1024,
              "scenes_duration": 3660,
              "image_count": 3,
              "images_size": 2048,
              "gallery_count": 1,
              "performer_count": 7,
              "studio_count": 2,
              "movie_count": 5,
              "tag_count": 9,
              "total_o_count": 4,
              "total_play_duration": 90,
              "total_play_count": 8,
              "scenes_played": 6
            }
            """
        let stats = try JSONDecoder().decode(LibraryStats.self, from: Data(json.utf8))
        #expect(stats.sceneCount == 12)
        #expect(stats.scenesSize == 1024)
        #expect(stats.scenesDuration == 3660)
        #expect(stats.imageCount == 3)
        #expect(stats.imagesSize == 2048)
        #expect(stats.galleryCount == 1)
        #expect(stats.performerCount == 7)
        #expect(stats.studioCount == 2)
        #expect(stats.tagCount == 9)
        #expect(stats.totalOCount == 4)
        #expect(stats.totalPlayCount == 8)
        #expect(stats.scenesPlayed == 6)
        #expect(stats.groupCount == nil)
        #expect(stats.groups == 5)
    }

    @Test("stats 解码：group_count 存在时优先，缺字段不报错")
    func groupCountWins() throws {
        let stats = try JSONDecoder().decode(
            LibraryStats.self,
            from: Data(#"{"group_count": 4, "movie_count": 9}"#.utf8)
        )
        #expect(stats.groups == 4)
        #expect(stats.sceneCount == nil)
        #expect(stats.totalPlayDuration == nil)
    }

    @Test("数字：缺失显示破折号，其余原样")
    func numberFormat() {
        #expect(StatsFormat.number(nil) == "—")
        #expect(StatsFormat.number(0) == "0")
        #expect(StatsFormat.number(1234) == "1234")
    }

    @Test("体积：B/KB/MB/GB/TB，≥100 不保留小数")
    func sizeFormat() {
        #expect(StatsFormat.size(nil) == "—")
        #expect(StatsFormat.size(0) == "0 B")
        #expect(StatsFormat.size(512) == "512 B")
        #expect(StatsFormat.size(1024) == "1.0 KB")
        #expect(StatsFormat.size(1536) == "1.5 KB")
        #expect(StatsFormat.size(1024 * 150) == "150 KB")
        #expect(StatsFormat.size(1024 * 1024) == "1.0 MB")
        #expect(StatsFormat.size(1024 * 1024 * 1024 * 1024) == "1.0 TB")
    }

    @Test("时长：小时 / 分秒 / 秒三档，缺失或非正数显示破折号")
    func durationFormat() {
        #expect(StatsFormat.duration(nil, language: .zh) == "—")
        #expect(StatsFormat.duration(0, language: .zh) == "—")
        #expect(StatsFormat.duration(59, language: .zh) == "59 秒")
        #expect(StatsFormat.duration(90, language: .zh) == "1 分 30 秒")
        #expect(StatsFormat.duration(3660, language: .zh) == "1 小时 1 分")
        #expect(StatsFormat.duration(90, language: .en) == "1m 30s")
        #expect(StatsFormat.duration(3660, language: .en) == "1h 1m")
        #expect(StatsFormat.duration(90, language: .ja) == "1分30秒")
    }

    @Test("统计查询请求包含全部 15 个字段")
    func queryCoversAllFields() {
        let document = StashAPI.statsDocument
        for field in [
            "scene_count", "scenes_size", "scenes_duration", "image_count", "images_size",
            "gallery_count", "performer_count", "studio_count", "group_count", "movie_count",
            "tag_count", "total_o_count", "total_play_duration", "total_play_count", "scenes_played",
        ] {
            #expect(document.contains(field), "missing \(field)")
        }
    }
}
