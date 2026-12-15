import Foundation

/// 关键词合并搜索：标题 / 路径 / 简介（q）+ 演员名 + 标签名 + 工作室名。
///
/// 为什么要四路（Flutter 版实测结论，原样保留）：v0.31 里 `q` 只覆盖短片自身字段，
/// 演员名与日文工作室名用 `q` 一条都搜不到，标签名只能命中一部分。
///
/// 性能要点：
/// 1. 四路并行，总耗时从「四路之和」降到「最慢的一路」；
/// 2. 每路只按 `page * perPage` 取够当前页，不再固定拉 1000 条；
/// 3. 结果按「关键词 + 排序 + 方向 + 筛选」缓存 60 秒，翻页不再从第 1 页重拉；
/// 4. 精确总数走「只查 id」的四路并集，不能把各路 `count` 相加（会虚高，页码错乱）。
actor SceneSearch {
    private struct Route: Sendable {
        var q: String?
        var filter: [String: JSONValue]?
    }

    private struct Entry: Sendable {
        var items: [Scene]
        var total: Int
        /// 拉取时覆盖到的条数；本次 need 不超过它才能复用。
        var need: Int
        var createdAt: Date

        func slice(page: Int, perPage: Int) -> FindResult<Scene> {
            let start = (page - 1) * perPage
            guard start < items.count else {
                return FindResult(count: total, items: [])
            }
            let end = min(start + perPage, items.count)
            return FindResult(count: total, items: Array(items[start..<end]))
        }
    }

    private let api: StashAPI
    private var cache: [String: Entry] = [:]
    private var order: [String] = []

    private static let ttl: TimeInterval = 60
    private static let maxEntries = 8
    /// 单路最多翻 8 页（每页最多 1000），与 Flutter 版一致，防止病态数据把内存打爆。
    private static let maxPages = 8

    init(api: StashAPI) {
        self.api = api
    }

    /// 任何写操作（编辑、批量、新建实体）后调用，让下一页不拿旧结果。
    func invalidate() {
        cache.removeAll()
        order.removeAll()
    }

    func search(
        term: String,
        page: Int,
        perPage: Int,
        sort: String,
        direction: String,
        filter: SceneFilter?
    ) async throws -> FindResult<Scene> {
        let filterJSON = filter?.toJSON() ?? [:]
        let key = Self.cacheKey(term: term, sort: sort, direction: direction, filter: filterJSON)
        let need = page * perPage

        if let cached = cache[key],
           cached.need >= need,
           Date.now.timeIntervalSince(cached.createdAt) < Self.ttl {
            return cached.slice(page: page, perPage: perPage)
        }

        let routes = await buildRoutes(term: term, filter: filterJSON)
        let api = self.api

        // 精确总数与主查询并行跑，避免串行叠加等待。
        async let exactTask: Int? = Self.countUnion(
            api: api, routes: routes, sort: sort, direction: direction
        )

        let buckets = await withTaskGroup(of: [Scene].self) { group in
            for route in routes {
                group.addTask {
                    await Self.collectRoute(
                        api: api,
                        route: route,
                        need: need,
                        sort: sort,
                        direction: direction
                    )
                }
            }
            var collected: [[Scene]] = []
            for await bucket in group { collected.append(bucket) }
            return collected
        }

        // 并集去重（同一短片可能同时命中标题与演员）。
        var merged: [String: Scene] = [:]
        for bucket in buckets {
            for scene in bucket { merged[scene.id] = scene }
        }
        var items = Array(merged.values)
        Self.sortScenes(&items, sort: sort, direction: direction)

        // 合并后不足 need 条说明各路都取完了，此时长度就是精确总数。
        var total = items.count
        if items.count >= need {
            let exact = await exactTask
            if let exact { total = exact }
        }

        let entry = Entry(items: items, total: total, need: need, createdAt: .now)
        store(entry, for: key)
        return entry.slice(page: page, perPage: perPage)
    }

    // MARK: - 路由

    private func buildRoutes(term: String, filter: [String: JSONValue]) async -> [Route] {
        var routes = [Route(q: term, filter: filter.isEmpty ? nil : filter)]
        let api = self.api

        let extras = await withTaskGroup(of: Route?.self) { group in
            group.addTask { await Self.performerRoute(api: api, term: term, filter: filter) }
            group.addTask { await Self.tagRoute(api: api, term: term, filter: filter) }
            group.addTask { await Self.studioRoute(api: api, term: term, filter: filter) }
            var out: [Route] = []
            for await route in group {
                if let route { out.append(route) }
            }
            return out
        }
        routes.append(contentsOf: extras)
        return routes
    }

    private static func performerRoute(
        api: StashAPI,
        term: String,
        filter: [String: JSONValue]
    ) async -> Route? {
        guard let found = try? await api.findPerformers(page: 1, perPage: 50, q: term),
              !found.items.isEmpty
        else { return nil }
        var merged = filter
        merged["performers"] = .object([
            "value": .array(found.items.map { .string($0.id) }),
            "modifier": "INCLUDES"
        ])
        return Route(q: nil, filter: merged)
    }

    private static func tagRoute(
        api: StashAPI,
        term: String,
        filter: [String: JSONValue]
    ) async -> Route? {
        guard let tags = try? await api.findTags(q: term), !tags.isEmpty else { return nil }
        var merged = filter
        merged["tags"] = .object([
            "value": .array(tags.map { .string($0.id) }),
            "modifier": "INCLUDES"
        ])
        return Route(q: nil, filter: merged)
    }

    private static func studioRoute(
        api: StashAPI,
        term: String,
        filter: [String: JSONValue]
    ) async -> Route? {
        guard let found = try? await api.findStudios(page: 1, perPage: 50, q: term),
              !found.items.isEmpty
        else { return nil }
        let ids = found.items.map(\.id)
        var merged = filter
        // 0.31+ 是 `studios`（HierarchicalMultiCriterionInput，modifier 必填）；
        // 早期版本没有该字段，用 studio_id 直接传数组。用错键会 422，
        // 而 422 在这第四路被吞掉，表现为「搜工作室名什么都搜不到」。
        if await api.sceneFilterSupportsStudios() {
            merged["studios"] = .object([
                "value": .array(ids.map { .string($0) }),
                "modifier": "INCLUDES"
            ])
        } else {
            merged["studio_id"] = .array(ids.map { .string($0) })
        }
        return Route(q: nil, filter: merged)
    }

    // MARK: - 收集

    private static func collectRoute(
        api: StashAPI,
        route: Route,
        need: Int,
        sort: String,
        direction: String
    ) async -> [Scene] {
        var out: [Scene] = []
        var pageNo = 1
        var left = need
        while left > 0, pageNo <= maxPages {
            let perPage = min(left, 1000)
            guard let result = try? await api.findScenes(
                page: pageNo,
                perPage: perPage,
                q: route.q,
                sort: sort,
                direction: direction,
                sceneFilter: route.filter
            ) else { break }
            out.append(contentsOf: result.items)
            if result.items.count < perPage { break }
            left -= result.items.count
            pageNo += 1
        }
        return out
    }

    /// 只查 id 的一路结果；任一路失败时 `ok = false`，用于判断并集是否可信。
    private struct IDUnion: Sendable {
        var ids: Set<String> = []
        var ok = true
    }

    /// 四路并集的精确条数；任一路失败返回 nil（调用方退回已合并条数，
    /// 宁可少报也不能把各路的 count 相加导致页码错乱）。
    private static func countUnion(
        api: StashAPI,
        routes: [Route],
        sort: String,
        direction: String
    ) async -> Int? {
        let result = await withTaskGroup(of: IDUnion.self) { group in
            for route in routes {
                group.addTask {
                    await Self.collectRouteIDs(
                        api: api, route: route, sort: sort, direction: direction
                    )
                }
            }
            var union = IDUnion()
            for await item in group {
                union.ids.formUnion(item.ids)
                union.ok = union.ok && item.ok
            }
            return union
        }
        return result.ok ? result.ids.count : nil
    }

    private static func collectRouteIDs(
        api: StashAPI,
        route: Route,
        sort: String,
        direction: String
    ) async -> IDUnion {
        var union = IDUnion()
        var pageNo = 1
        do {
            while pageNo <= maxPages {
                let result = try await api.sceneIDs(
                    page: pageNo,
                    perPage: 1000,
                    q: route.q,
                    sort: sort,
                    direction: direction,
                    sceneFilter: route.filter
                )
                if result.ids.isEmpty { break }
                union.ids.formUnion(result.ids)
                if pageNo * 1000 >= result.count { break }
                pageNo += 1
            }
            return union
        } catch {
            union.ok = false
            return union
        }
    }

    // MARK: - 排序与缓存

    /// 客户端排序（合并搜索用）：空日期 / 空值永远排最后，与 Flutter 版一致。
    static func sortScenes(_ list: inout [Scene], sort: String, direction: String) {
        let descending = direction == "DESC"
        list.sort { lhs, rhs in
            let lkey = sortKey(lhs, sort: sort)
            let rkey = sortKey(rhs, sort: sort)
            let lEmpty = lkey.isEmpty
            let rEmpty = rkey.isEmpty
            if lEmpty && rEmpty { return false }
            if lEmpty { return false }
            if rEmpty { return true }
            let compared = compare(lhs, rhs, sort: sort)
            if compared == 0 { return false }
            return descending ? compared > 0 : compared < 0
        }
    }

    private static func sortKey(_ scene: Scene, sort: String) -> String {
        switch sort {
        case "title": return scene.title
        case "rating": return "\(scene.rating100)"
        case "o_counter": return "\(scene.oCounter)"
        case "play_count": return "\(scene.playCount)"
        case "duration": return "\(scene.duration)"
        case "created_at": return scene.createdAt
        case "performer_count": return "\(scene.performers.count)"
        case "tag_count": return "\(scene.tags.count)"
        case "studio": return scene.studio?.name ?? ""
        default: return scene.date
        }
    }

    private static func compare(_ lhs: Scene, _ rhs: Scene, sort: String) -> Int {
        switch sort {
        case "title": return cmp(lhs.title.lowercased(), rhs.title.lowercased())
        case "rating": return cmp(lhs.rating100, rhs.rating100)
        case "o_counter": return cmp(lhs.oCounter, rhs.oCounter)
        case "play_count": return cmp(lhs.playCount, rhs.playCount)
        case "duration": return cmp(lhs.duration, rhs.duration)
        case "created_at": return cmp(lhs.createdAt, rhs.createdAt)
        case "performer_count": return cmp(lhs.performers.count, rhs.performers.count)
        case "tag_count": return cmp(lhs.tags.count, rhs.tags.count)
        case "studio": return cmp(lhs.studio?.name ?? "", rhs.studio?.name ?? "")
        default: return cmp(lhs.date, rhs.date)
        }
    }

    private static func cmp(_ lhs: String, _ rhs: String) -> Int {
        if lhs < rhs { return -1 }
        if lhs > rhs { return 1 }
        return 0
    }

    private static func cmp(_ lhs: Int, _ rhs: Int) -> Int {
        if lhs < rhs { return -1 }
        if lhs > rhs { return 1 }
        return 0
    }

    private func store(_ entry: Entry, for key: String) {
        if cache[key] == nil {
            order.append(key)
        }
        cache[key] = entry
        while order.count > Self.maxEntries {
            let oldest = order.removeFirst()
            cache.removeValue(forKey: oldest)
        }
    }

    private static func cacheKey(
        term: String,
        sort: String,
        direction: String,
        filter: [String: JSONValue]
    ) -> String {
        var filterText = ""
        if !filter.isEmpty {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            if let data = try? encoder.encode(filter), let text = String(data: data, encoding: .utf8) {
                filterText = text
            }
        }
        return "\(term)\u{1}\(sort)\u{1}\(direction)\u{1}\(filterText)"
    }
}
