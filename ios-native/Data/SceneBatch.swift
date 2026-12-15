import Foundation

/// 批量写短片的执行细节：分块、并发、连续失败中止。
///
/// 这些口径与 Flutter 版逐条对齐（ARCHITECTURE §5 已更正）：
/// - `bulkSceneUpdate` 每 **100 个 id** 一块；
/// - 逐条接口每 **4 条** 一组并发；
/// - **连续 3 块失败**中止任务。
enum SceneBatch {
    static let chunkSize = 100
    static let perIDConcurrency = 4
    /// 连续失败阈值：一次抖动不停任务，连续三块都失败才认为服务器不可达。
    static let consecutiveFailureLimit = 3

    /// 按固定大小切片。空数组返回空（不要返回一个空块）。
    static func chunks<T>(_ items: [T], size: Int) -> [[T]] {
        guard size > 0, !items.isEmpty else { return [] }
        var result: [[T]] = []
        var index = 0
        while index < items.count {
            let end = min(index + size, items.count)
            result.append(Array(items[index..<end]))
            index = end
        }
        return result
    }

    /// 批量写字段（收藏 / 评分 / 标签 / 演员 / 工作室 / 集合）。
    static func applyFields(
        api: StashAPI,
        ids: [String],
        fields: [String: JSONValue],
        context: BatchContext
    ) async {
        var consecutive = 0
        for chunk in chunks(ids, size: chunkSize) {
            if await context.isCancelled() { return }
            do {
                try await api.bulkUpdateScenes(ids: chunk, fields: fields)
                await context.bump(done: chunk.count)
                consecutive = 0
            } catch {
                await context.bump(failed: chunk.count)
                consecutive += 1
                if consecutive >= consecutiveFailureLimit {
                    await context.abort()
                    return
                }
            }
        }
    }

    /// 批量标记已看：Stash 没有批量接口，逐个加一条播放记录（4 路并发）。
    static func markPlayed(
        api: StashAPI,
        ids: [String],
        context: BatchContext
    ) async {
        var consecutive = 0
        for chunk in chunks(ids, size: perIDConcurrency) {
            if await context.isCancelled() { return }

            let succeeded = await withTaskGroup(of: Bool.self) { group in
                for id in chunk {
                    group.addTask {
                        do {
                            _ = try await api.addPlay(sceneID: id)
                            return true
                        } catch {
                            return false
                        }
                    }
                }
                var results: [Bool] = []
                for await ok in group { results.append(ok) }
                return results
            }

            var done = 0
            var failed = 0
            for ok in succeeded {
                if ok {
                    done += 1
                    consecutive = 0
                } else {
                    failed += 1
                }
            }
            await context.bump(done: done, failed: failed)
            if failed > 0 {
                consecutive += 1
                if consecutive >= consecutiveFailureLimit {
                    await context.abort()
                    return
                }
            }
        }
    }

    /// 只给「还没有工作室」的短片设置工作室，避免整批空转（与 Flutter 一致）。
    static func targetsMissingStudio(_ scenes: [Scene]) -> [String] {
        scenes.filter { $0.studio == nil }.map(\.id)
    }

    /// 只给「还缺这些演员」的短片追加，避免重复写入。
    static func targetsMissingPerformers(_ scenes: [Scene], performerIDs: Set<String>) -> [String] {
        scenes
            .filter { scene in
                let existing = Set(scene.performers.map(\.id))
                return !performerIDs.isSubset(of: existing)
            }
            .map(\.id)
    }

    // MARK: - 批量字段构造

    static func favorites(_ organized: Bool) -> [String: JSONValue] {
        ["organized": .bool(organized)]
    }

    static func rating(_ value: Int) -> [String: JSONValue] {
        ["rating100": .int(value)]
    }

    static func tags(_ ids: [String], add: Bool) -> [String: JSONValue] {
        ["tag_ids": .object([
            "ids": .array(ids.map { .string($0) }),
            "mode": .string(add ? "ADD" : "REMOVE")
        ])]
    }

    static func performers(_ ids: [String]) -> [String: JSONValue] {
        ["performer_ids": .object([
            "ids": .array(ids.map { .string($0) }),
            "mode": "ADD"
        ])]
    }

    static func studio(_ id: String) -> [String: JSONValue] {
        ["studio_id": .string(id)]
    }

    static func groups(_ ids: [String]) -> [String: JSONValue] {
        ["group_ids": .object([
            "ids": .array(ids.map { .string($0) }),
            "mode": "ADD"
        ])]
    }
}
