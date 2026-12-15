import Foundation
import Observation

/// 刮削页状态：源加载、三模式查询、候选预览与写回。
///
/// 与 Flutter 的 `scrape_page.dart` 对齐：片段 / 名称 / URL 三种方式，
/// 结果列表 → 预览 → 应用写回；只调用 Stash GraphQL 与外部图片 URL。
@MainActor
@Observable
final class ScrapeModel {
    enum Mode: String, CaseIterable, Identifiable, Sendable {
        case fragment
        case name
        case url

        var id: String { rawValue }

        var title: String {
            switch self {
            case .fragment: return "片段削刮"
            case .name: return "名称"
            case .url: return "URL"
            }
        }
    }

    /// 名称模式的一个源：Stash-box 或本地刮削器。
    struct QuerySource: Identifiable, Sendable {
        let id: String
        let label: String
        let source: ScrapeSource
    }

    let kind: ScrapeKind
    let targetID: String
    let targetTitle: String

    private let api: StashAPI

    private(set) var scrapers: [Scraper] = []
    private(set) var boxes: [StashBox] = []
    private(set) var isLoadingSources = false

    var mode: Mode

    var query = ""
    var url = ""

    private(set) var sceneResults: [ScrapedScene] = []
    private(set) var performerResults: [ScrapedPerformer] = []
    private(set) var studioResults: [ScrapedStudio] = []

    private(set) var started = false
    private(set) var isLoading = false
    private(set) var errorMessage = ""

    var previewIndex: Int?
    var includeImage = true
    private(set) var isApplying = false
    private(set) var applyMessage = ""
    private(set) var applyFailed = false

    var toastMessage: String?
    var toastIsError = false

    init(kind: ScrapeKind, targetID: String, targetTitle: String, api: StashAPI) {
        self.kind = kind
        self.targetID = targetID
        self.targetTitle = targetTitle
        self.api = api
        // 工作室只支持按名称查 Stash-box，与 Flutter 一样默认落在名称模式。
        mode = kind == .studio ? .name : .fragment
    }

    // MARK: - 源

    var segmentSources: [Scraper] {
        scrapers.filter { $0.supportsFragment(kind) }
    }

    var querySources: [QuerySource] {
        var out: [QuerySource] = []
        for (index, box) in boxes.enumerated() {
            out.append(
                QuerySource(
                    id: "box-\(index)",
                    label: "\(box.displayName)（Stash-box）",
                    source: .stashBox(index: index)
                )
            )
        }
        if kind != .studio {
            for scraper in scrapers where scraper.supportsName(kind) {
                out.append(
                    QuerySource(
                        id: "scraper-\(scraper.id)",
                        label: scraper.name,
                        source: .scraper(id: scraper.id)
                    )
                )
            }
        }
        return out
    }

    /// 源加载失败不阻塞 URL 削刮（与 Flutter 一致）。
    func loadSources() async {
        guard !isLoadingSources else { return }
        isLoadingSources = true
        defer { isLoadingSources = false }

        if kind != .studio {
            let loaded = try? await api.scrapers(kind: kind)
            scrapers = loaded ?? []
        }
        let loadedBoxes = try? await api.stashBoxes()
        boxes = loadedBoxes ?? []
    }

    // MARK: - 查询

    func scrapeFragment(_ scraper: Scraper) async {
        await run {
            switch kind {
            case .scene:
                sceneResults = try await api.scrapeSceneFragment(
                    source: .scraper(id: scraper.id),
                    sceneID: targetID
                )
            case .performer:
                let input = await localPerformerInput()
                performerResults = try await api.scrapePerformerFragment(
                    source: .scraper(id: scraper.id),
                    performerInput: input
                )
            case .studio:
                break
            }
        }
    }

    /// Stash-box 不支持片段输入；片段模式用本地演员名字自动去 box 搜索。
    func scrapeBoxFragment(_ box: StashBox, index: Int) async {
        guard kind == .performer else { return }
        started = true
        isLoading = true
        errorMessage = ""
        clearResults()
        defer { isLoading = false }

        do {
            let performer = try await api.performer(id: targetID)
            let name = performer?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty else {
                errorMessage = "本地演员无名称，无法用名字搜索 Stash-box"
                return
            }
            performerResults = try await api.scrapePerformerByName(
                source: .stashBox(index: index),
                term: name
            )
            if performerResults.isEmpty {
                errorMessage = "没有刮削到结果。可换一个源重试。"
            }
        } catch {
            errorMessage = L10n.t("刮削失败：{error}", ["error": friendly(error)])
        }
    }

    func scrapeQuery(_ source: QuerySource) async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        await run {
            switch kind {
            case .scene:
                sceneResults = try await api.scrapeSceneByName(source: source.source, term: term)
            case .performer:
                performerResults = try await api.scrapePerformerByName(source: source.source, term: term)
            case .studio:
                let result = try await api.scrapeStudioByName(source: source.source, term: term)
                studioResults = result.map { [$0] } ?? []
            }
        }
    }

    func scrapeURL() async {
        let text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        await run {
            switch kind {
            case .scene:
                sceneResults = try await api.scrapeSceneURL(text)
            case .performer:
                performerResults = try await api.scrapePerformerURL(text)
            case .studio:
                break
            }
        }
    }

    private func run(_ body: () async throws -> Void) async {
        started = true
        isLoading = true
        errorMessage = ""
        clearResults()
        defer { isLoading = false }

        do {
            try await body()
            if resultCount == 0, errorMessage.isEmpty {
                errorMessage = "没有刮削到结果。可点底部「换削刮器」换一个源重试。"
            }
        } catch {
            errorMessage = L10n.t("刮削失败：{error}", ["error": friendly(error)])
        }
    }

    func reset() {
        started = false
        isLoading = false
        errorMessage = ""
        previewIndex = nil
        clearResults()
    }

    private func clearResults() {
        sceneResults = []
        performerResults = []
        studioResults = []
        previewIndex = nil
    }

    /// 本地演员字段拼成 `performer_input`（0.31.1 片段模式不支持 performer_id）。
    private func localPerformerInput() async -> [String: JSONValue] {
        guard let performer = try? await api.performer(id: targetID) else { return [:] }
        var input: [String: JSONValue] = [:]
        func put(_ key: String, _ value: String) {
            guard !value.isEmpty else { return }
            input[key] = .string(value)
        }
        put("name", performer.name)
        if !performer.aliasList.isEmpty {
            input["aliases"] = .string(performer.aliasList.joined(separator: ", "))
        }
        put("birthdate", performer.birthdate)
        put("ethnicity", performer.ethnicity)
        put("country", performer.country)
        put("measurements", performer.measurements)
        put("details", performer.details)
        return input
    }

    // MARK: - 结果展示

    var resultCount: Int {
        switch kind {
        case .scene: return sceneResults.count
        case .performer: return performerResults.count
        case .studio: return studioResults.count
        }
    }

    func resultTitle(at index: Int) -> String {
        switch kind {
        case .scene:
            let title = sceneResults[index].title
            return title.isEmpty ? "（无标题）" : title
        case .performer:
            let name = performerResults[index].name
            return name.isEmpty ? "（无名称）" : name
        case .studio:
            let name = studioResults[index].name
            return name.isEmpty ? "（无名称）" : name
        }
    }

    func resultSubtitle(at index: Int) -> String {
        switch kind {
        case .scene:
            return sceneResults[index].date
        case .performer:
            let performer = performerResults[index]
            return [performer.country, performer.birthdate]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
        case .studio:
            return studioResults[index].urls.first ?? ""
        }
    }

    /// 预览行：与 Flutter `_previewRows` 同字段、同拼接顺序。
    var previewRows: [String] {
        guard let index = previewIndex, index >= 0, index < resultCount else { return [] }

        func join(_ names: [String]) -> String {
            names.filter { !$0.isEmpty }.joined(separator: "、")
        }

        var rows: [String] = []
        func add(_ label: String, _ value: String) {
            guard !value.isEmpty else { return }
            rows.append("\(label)：\(value)")
        }

        switch kind {
        case .scene:
            let scene = sceneResults[index]
            add("标题", scene.title)
            add("日期", scene.date)
            if let studio = scene.studio { add("工作室", studio.name) }
            add("简介", scene.details)
            if !scene.performers.isEmpty {
                add("演员", join(scene.performers.map(\.name)))
            }
            if !scene.tags.isEmpty {
                add("标签", join(scene.tags.map(\.name)))
            }
            if !scene.urls.isEmpty { rows.append("URL：" + scene.urls.joined(separator: " ")) }
        case .performer:
            let performer = performerResults[index]
            add("名称", performer.name)
            add("区别名", performer.disambiguation)
            if !performer.aliases.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                add("别名", performer.aliases)
            }
            add("出生日期", performer.birthdate)
            add("国籍", performer.country)
            add("族裔", performer.ethnicity)
            add("三围", performer.measurements)
            add("从业年限", performer.careerText)
            add("简介", performer.details)
            if !performer.tags.isEmpty {
                add("标签", join(performer.tags.map(\.name)))
            }
        case .studio:
            let studio = studioResults[index]
            add("名称", studio.name)
            if !studio.urls.isEmpty { rows.append("URL：" + studio.urls.joined(separator: " ")) }
        }
        return rows
    }

    var previewImageReference: String {
        guard let index = previewIndex, index >= 0, index < resultCount else { return "" }
        switch kind {
        case .scene: return sceneResults[index].image
        case .performer: return performerResults[index].images.first ?? ""
        case .studio: return studioResults[index].image
        }
    }

    // MARK: - 写回

    /// 返回 true 表示已成功写回，调用方负责关闭页面并刷新详情。
    func apply() async -> Bool {
        guard let index = previewIndex, index >= 0, index < resultCount else { return false }
        isApplying = true
        applyMessage = ""
        applyFailed = false
        defer { isApplying = false }

        do {
            var count = 0
            var nameSkipped = false

            switch kind {
            case .scene:
                count = try await api.applyScrapedScene(
                    sceneResults[index],
                    targetID: targetID,
                    includeImage: includeImage
                )
            case .performer:
                let scraped = performerResults[index]
                var writeName = true
                let scrapedName = scraped.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !scrapedName.isEmpty {
                    var localName = ""
                    let local = try? await api.performer(id: targetID)
                    if let local = local {
                        localName = local.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    let nameToWrite = localName.isEmpty ? scrapedName : localName
                    if !nameToWrite.isEmpty {
                        let duplicates = try? await api.findPerformers(
                            page: 1,
                            perPage: 50,
                            q: nameToWrite
                        )
                        if let duplicates = duplicates {
                            let clash = duplicates.items.contains {
                                $0.id != targetID
                                    && $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                        == nameToWrite.lowercased()
                            }
                            if clash {
                                writeName = false
                                nameSkipped = true
                            }
                        }
                    }
                }
                count = try await api.applyScrapedPerformer(
                    scraped,
                    targetID: targetID,
                    includeImage: includeImage,
                    writeName: writeName
                )
            case .studio:
                count = try await api.applyScrapedStudio(
                    studioResults[index],
                    targetID: targetID,
                    includeImage: includeImage
                )
            }

            applyMessage = nameSkipped
                ? L10n.t("已写入 {count} 个字段（名字与库中已有演员冲突，未写入）", ["count": count])
                : L10n.t("已写入 {count} 个字段", ["count": count])
            return true
        } catch {
            applyFailed = true
            applyMessage = L10n.t("写回失败：{error}", ["error": friendly(error)])
            return false
        }
    }

    // MARK: - 错误文案

    /// 把服务端 / 网络错误转成可读提示（与 Flutter `_friendlyErr` 同口径）。
    func friendly(_ error: Error) -> String {
        let text = (error as? StashError)?.errorDescription ?? error.localizedDescription
        let lower = text.lowercased()

        if lower.contains("not implemented") {
            return "该刮削方式服务端不支持，请切换刮削方式或换一个源"
        }
        if text.contains("404") {
            return "目标站点返回 404（内容不存在或页面已失效），可换刮削器重试"
        }
        if text.contains("超时") || lower.contains("timeout") || lower.contains("socketexception")
            || lower.contains("clientexception") || text.contains("连接") {
            return "站点响应超时或连接失败，请稍后重试或换一个源"
        }
        if let regex = try? NSRegularExpression(pattern: #"scraper (\S+): failed to load URL"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text) {
            return L10n.t(
                "刮削器 {name} 抓取站点失败（站点不可访问或页面变化），可换削刮器",
                ["name": String(text[range])]
            )
        }
        return text
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastMessage = message
        toastIsError = isError
    }
}
