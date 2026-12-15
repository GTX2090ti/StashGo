import Foundation

/// 削刮：源枚举、三模式查询与写回（ScrapeSingleScene / ScrapeSinglePerformer /
/// ScrapeSingleStudio / ScrapeSceneURL / ScrapePerformerURL / ListScrapers / stashBoxes）。
///
/// 只调用 Stash 的 GraphQL 与外部图片 URL，客户端不实现任何刮削逻辑；
/// 写回语义逐条对齐 Flutter 的 `applyScrapedScene` / `applyScrapedPerformer` /
/// `applyScrapedStudio`：空字段不写、标签取并集、库内没有的实体按名复用或新建。
extension StashAPI {
    /// 刮削是慢操作（要等外部站点响应），与 Flutter 一样放到 180 秒。
    static let scrapeTimeout: TimeInterval = 180

    static let scrapedSceneSelection = """
        title details date duration urls image
        studio { stored_id name urls image }
        performers { stored_id name disambiguation birthdate details country ethnicity measurements urls tags { stored_id name } }
        tags { stored_id name }
        """

    static let scrapedPerformerSelection = """
        stored_id name disambiguation aliases birthdate gender country ethnicity hair_color eye_color height weight
        measurements fake_tits tattoos piercings career_start career_end details urls images tags { stored_id name }
        """

    static let scrapedStudioSelection = "stored_id name urls image"

    // MARK: - 源

    /// 已安装的本地刮削器。工作室不查（Flutter 的工作室只走 Stash-box）。
    func scrapers(kind: ScrapeKind) async throws -> [Scraper] {
        let document = """
            query ListScrapers($types: [ScrapeContentType!]!) {
              listScrapers(types: $types) {
                id name
                scene { supported_scrapes }
                performer { supported_scrapes }
              }
            }
            """
        let payload: ScrapersPayload = try await request(
            document,
            variables: ["types": .array([.string(kind.contentType)])],
            timeout: 30
        )
        return payload.listScrapers ?? []
    }

    /// 服务端配置的 Stash-box。数组顺序就是 `stash_box_index`。
    func stashBoxes() async throws -> [StashBox] {
        let document = """
            query {
              configuration { general { stashBoxes { name endpoint } } }
            }
            """
        let payload: ConfigurationPayload = try await request(document, timeout: 20)
        let boxes = payload.configuration?.general?.stashBoxes ?? []
        return boxes.compactMap { box in
            let name = box.name ?? ""
            let endpoint = box.endpoint ?? ""
            guard !name.isEmpty || !endpoint.isEmpty else { return nil }
            return StashBox(name: name, endpoint: endpoint)
        }
    }

    // MARK: - 短片刮削

    func scrapeSceneFragment(source: ScrapeSource, sceneID: String) async throws -> [ScrapedScene] {
        try await scrapeScenes(source: source, input: ["scene_id": .string(sceneID)])
    }

    func scrapeSceneByName(source: ScrapeSource, term: String) async throws -> [ScrapedScene] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return try await scrapeScenes(source: source, input: ["query": .string(trimmed)])
    }

    func scrapeSceneURL(_ url: String) async throws -> [ScrapedScene] {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let document = """
            query ScrapeSceneURL($url: String!) {
              scrapeSceneURL(url: $url) { \(Self.scrapedSceneSelection) }
            }
            """
        let payload: ScrapedSceneURLPayload = try await request(
            document,
            variables: ["url": .string(trimmed)],
            timeout: Self.scrapeTimeout
        )
        return payload.scrapeSceneURL.map { [$0] } ?? []
    }

    private func scrapeScenes(source: ScrapeSource, input: [String: JSONValue]) async throws -> [ScrapedScene] {
        let document = """
            query ScrapeSingleScene($source: ScraperSourceInput!, $input: ScrapeSingleSceneInput!) {
              scrapeSingleScene(source: $source, input: $input) { \(Self.scrapedSceneSelection) }
            }
            """
        let payload: ScrapedSceneListPayload = try await request(
            document,
            variables: ["source": .object(source.json), "input": .object(input)],
            timeout: Self.scrapeTimeout
        )
        return (payload.scrapeSingleScene ?? []).compactMap { $0 }
    }

    // MARK: - 演员刮削

    /// 本地刮削器的片段模式：0.31.1 的 `scrapeSinglePerformer` 只接受
    /// `performer_input`（传 performer_id 会直接 not implemented），
    /// 所以调用方先把本地演员字段拼成 input。
    func scrapePerformerFragment(
        source: ScrapeSource,
        performerInput: [String: JSONValue]
    ) async throws -> [ScrapedPerformer] {
        try await scrapePerformers(
            source: source,
            input: ["performer_input": .object(performerInput)]
        )
    }

    func scrapePerformerByName(source: ScrapeSource, term: String) async throws -> [ScrapedPerformer] {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return try await scrapePerformers(source: source, input: ["query": .string(trimmed)])
    }

    func scrapePerformerURL(_ url: String) async throws -> [ScrapedPerformer] {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let document = """
            query ScrapePerformerURL($url: String!) {
              scrapePerformerURL(url: $url) { \(Self.scrapedPerformerSelection) }
            }
            """
        let payload: ScrapedPerformerURLPayload = try await request(
            document,
            variables: ["url": .string(trimmed)],
            timeout: Self.scrapeTimeout
        )
        return payload.scrapePerformerURL.map { [$0] } ?? []
    }

    private func scrapePerformers(
        source: ScrapeSource,
        input: [String: JSONValue]
    ) async throws -> [ScrapedPerformer] {
        let document = """
            query ScrapeSinglePerformer($source: ScraperSourceInput!, $input: ScrapeSinglePerformerInput!) {
              scrapeSinglePerformer(source: $source, input: $input) { \(Self.scrapedPerformerSelection) }
            }
            """
        let payload: ScrapedPerformerListPayload = try await request(
            document,
            variables: ["source": .object(source.json), "input": .object(input)],
            timeout: Self.scrapeTimeout
        )
        return (payload.scrapeSinglePerformer ?? []).compactMap { $0 }
    }

    // MARK: - 工作室刮削

    /// 工作室只支持按名称查 Stash-box（Flutter 同口径）。
    func scrapeStudioByName(source: ScrapeSource, term: String) async throws -> ScrapedStudio? {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let document = """
            query ScrapeSingleStudio($source: ScraperSourceInput!, $input: ScrapeSingleStudioInput!) {
              scrapeSingleStudio(source: $source, input: $input) { \(Self.scrapedStudioSelection) }
            }
            """
        let payload: ScrapedStudioPayload = try await request(
            document,
            variables: ["source": .object(source.json), "input": .object(["query": .string(trimmed)])],
            timeout: Self.scrapeTimeout
        )
        return payload.scrapeSingleStudio
    }

    // MARK: - 写回短片

    /// 写回短片刮削结果：只写非空字段；标签与本地已有标签取并集；
    /// 默认保留本地已有工作室（`keepOriginalStudio`，Flutter 的默认行为）。
    @discardableResult
    func applyScrapedScene(
        _ scraped: ScrapedScene,
        targetID: String,
        includeImage: Bool,
        keepOriginalStudio: Bool = true
    ) async throws -> Int {
        var input: [String: JSONValue] = [:]
        var changed = 0

        func put(_ key: String, _ value: String) {
            guard !value.isEmpty else { return }
            input[key] = .string(value)
            changed += 1
        }

        put("title", scraped.title)
        put("details", scraped.details)
        put("date", scraped.date)

        // 工作室保留判断与标签并集都要看本地现状；查询失败按原逻辑继续写。
        var current: Scene?
        if scraped.studio != nil || !scraped.tags.isEmpty {
            current = try? await scene(id: targetID)
        }

        if let studio = scraped.studio {
            let shouldWrite = !(keepOriginalStudio && current?.studio != nil)
            if shouldWrite, let studioID = await resolveStudioID(studio) {
                input["studio_id"] = .string(studioID)
                changed += 1
            }
        }

        if !scraped.performers.isEmpty {
            var ids: [String] = []
            for performer in scraped.performers {
                if let id = await resolvePerformerID(performer) { ids.append(id) }
            }
            if !ids.isEmpty {
                input["performer_ids"] = .array(ids.map { .string($0) })
                changed += 1
            }
        }

        if !scraped.tags.isEmpty {
            var ids = Set((current?.tags ?? []).map(\.id))
            for tag in scraped.tags {
                if let id = await resolveTagID(tag) { ids.insert(id) }
            }
            if !ids.isEmpty {
                input["tag_ids"] = .array(ids.map { .string($0) })
                changed += 1
            }
        }

        if !scraped.urls.isEmpty {
            input["urls"] = .array(scraped.urls.map { .string($0) })
            changed += 1
        }

        if includeImage, !scraped.image.isEmpty,
           let base64 = await Self.fetchImageAsBase64(scraped.image) {
            input["cover_image"] = .string(base64)
            changed += 1
        }

        if changed > 0 {
            try await updateScene(id: targetID, fields: input)
        }
        return changed
    }

    // MARK: - 写回演员

    /// 写回演员刮削结果。`keepOriginalName` 默认保留本地名字；
    /// `writeName = false` 用于名字与库中已有演员冲突时跳过 name
    /// （`performers.name` 有 UNIQUE 约束，直接写会失败）。
    @discardableResult
    func applyScrapedPerformer(
        _ scraped: ScrapedPerformer,
        targetID: String,
        includeImage: Bool,
        keepOriginalName: Bool = true,
        writeName: Bool = true
    ) async throws -> Int {
        var input: [String: JSONValue] = [:]
        var changed = 0

        func put(_ key: String, _ value: String) {
            guard !value.isEmpty else { return }
            input[key] = .string(value)
            changed += 1
        }

        var local: Performer?
        if (writeName && keepOriginalName) || !scraped.tags.isEmpty {
            local = try? await performer(id: targetID)
        }

        if writeName {
            var nameToWrite = scraped.name
            if keepOriginalName {
                let localName = (local?.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !localName.isEmpty { nameToWrite = localName }
            }
            put("name", nameToWrite)
        }

        put("disambiguation", scraped.disambiguation)

        if !scraped.aliases.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let list = scraped.aliases
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !list.isEmpty {
                input["alias_list"] = .array(list.map { .string($0) })
                changed += 1
            }
        }

        put("birthdate", scraped.birthdate)
        put("gender", scraped.gender)
        put("country", scraped.country)
        put("ethnicity", scraped.ethnicity)
        put("hair_color", scraped.hairColor)
        put("eye_color", scraped.eyeColor)
        put("measurements", scraped.measurements)
        put("fake_tits", scraped.fakeTits)
        put("tattoos", scraped.tattoos)
        put("piercings", scraped.piercings)
        put("details", scraped.details)

        if let height = Int(scraped.height), height > 0 {
            input["height_cm"] = .int(height)
            changed += 1
        }
        if let weight = Int(scraped.weight), weight > 0 {
            input["weight"] = .int(weight)
            changed += 1
        }

        if !scraped.careerText.isEmpty {
            input["career_length"] = .string(scraped.careerText)
            changed += 1
        }

        if !scraped.urls.isEmpty {
            input["urls"] = .array(scraped.urls.map { .string($0) })
            changed += 1
        }

        if !scraped.tags.isEmpty {
            var ids = Set((local?.tags ?? []).map(\.id))
            for tag in scraped.tags {
                if let id = await resolveTagID(tag) { ids.insert(id) }
            }
            if !ids.isEmpty {
                input["tag_ids"] = .array(ids.map { .string($0) })
                changed += 1
            }
        }

        if includeImage, let reference = scraped.images.first,
           let base64 = await Self.fetchImageAsBase64(reference) {
            input["image"] = .string(base64)
            changed += 1
        }

        if changed > 0 {
            try await updatePerformer(id: targetID, fields: input)
        }
        return changed
    }

    // MARK: - 写回工作室

    @discardableResult
    func applyScrapedStudio(
        _ scraped: ScrapedStudio,
        targetID: String,
        includeImage: Bool
    ) async throws -> Int {
        var input: [String: JSONValue] = [:]
        var changed = 0

        if !scraped.urls.isEmpty {
            input["urls"] = .array(scraped.urls.map { .string($0) })
            changed += 1
        }
        if includeImage, !scraped.image.isEmpty,
           let base64 = await Self.fetchImageAsBase64(scraped.image) {
            input["image"] = .string(base64)
            changed += 1
        }

        if changed > 0 {
            try await updateStudio(id: targetID, fields: input)
        }
        return changed
    }

    // MARK: - 名称解析（库内已有就复用，没有就新建）

    private func resolvePerformerID(_ scraped: ScrapedPerformer) async -> String? {
        if !scraped.storedID.isEmpty { return scraped.storedID }
        let name = scraped.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let found = await findPerformerIDByName(name) { return found }
        do {
            return try await createPerformer(fields: ["name": .string(name)])
        } catch {
            return await findPerformerIDByName(name)
        }
    }

    private func findPerformerIDByName(_ name: String) async -> String? {
        guard let result = try? await findPerformers(page: 1, perPage: 20, q: name) else {
            return nil
        }
        let key = name.lowercased()
        return result.items.first {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key
        }?.id
    }

    private func resolveTagID(_ scraped: ScrapedTag) async -> String? {
        if !scraped.storedID.isEmpty { return scraped.storedID }
        let name = scraped.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let found = await findTagsByName(name)
        if let first = found.first { return first.id }
        do {
            return try await createTag(name: name)
        } catch {
            // 并发创建或名称匹配规则有差异：再查一次，仍查不到就跳过这个标签。
            let again = await findTagsByName(name)
            return again.first?.id
        }
    }

    private func resolveStudioID(_ scraped: ScrapedStudio) async -> String? {
        if !scraped.storedID.isEmpty { return scraped.storedID }
        let name = scraped.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let found = await findStudiosByName(name)
        if let first = found.first { return first.id }
        do {
            return try await createStudio(name: name)
        } catch {
            let again = await findStudiosByName(name)
            return again.first?.id
        }
    }

    // MARK: - 图片转 base64

    /// 刮削器给的是外部图片 URL，下载后转 data URI 写回（`cover_image` / `image`）。
    /// 失败返回 nil，不影响文字字段写回。
    static func fetchImageAsBase64(_ reference: String) async -> String? {
        if reference.hasPrefix("data:") { return reference }
        guard reference.lowercased().hasPrefix("http://") || reference.lowercased().hasPrefix("https://"),
              let url = URL(string: reference)
        else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 25
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty
            else { return nil }
            return "data:image/jpeg;base64," + data.base64EncodedString()
        } catch {
            return nil
        }
    }

    // MARK: - 响应壳

    private struct ScrapersPayload: Decodable, Sendable {
        let listScrapers: [Scraper]?
    }

    private struct ConfigurationPayload: Decodable, Sendable {
        struct Configuration: Decodable, Sendable {
            struct General: Decodable, Sendable {
                struct Box: Decodable, Sendable {
                    let name: String?
                    let endpoint: String?
                }
                let stashBoxes: [Box]?
            }
            let general: General?
        }
        let configuration: Configuration?
    }

    private struct ScrapedSceneListPayload: Decodable, Sendable {
        let scrapeSingleScene: [ScrapedScene?]?
    }

    private struct ScrapedSceneURLPayload: Decodable, Sendable {
        let scrapeSceneURL: ScrapedScene?
    }

    private struct ScrapedPerformerListPayload: Decodable, Sendable {
        let scrapeSinglePerformer: [ScrapedPerformer?]?
    }

    private struct ScrapedPerformerURLPayload: Decodable, Sendable {
        let scrapePerformerURL: ScrapedPerformer?
    }

    private struct ScrapedStudioPayload: Decodable, Sendable {
        let scrapeSingleStudio: ScrapedStudio?
    }
}
