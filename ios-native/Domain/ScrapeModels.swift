import Foundation

/// 刮削对象：短片 / 演员 / 工作室。
enum ScrapeKind: String, CaseIterable, Sendable {
    case scene
    case performer
    case studio

    /// `listScrapers(types:)` 的枚举值。
    var contentType: String {
        switch self {
        case .scene: return "SCENE"
        case .performer: return "PERFORMER"
        case .studio: return "STUDIO"
        }
    }

    var displayName: String {
        switch self {
        case .scene: return "短片"
        case .performer: return "演员"
        case .studio: return "工作室"
        }
    }
}

/// 刮削来源。
///
/// 与 Flutter 的 `_QuerySource.dict` 对齐：本地刮削器传 `scraper_id`；
/// Stash-box 传 `stash_box_index`——0.31.1 里 `stash_box_endpoint` 字段存在，
/// 但 scrapeSingle* 的 resolver 没实现，传了会整条查询报 not implemented。
enum ScrapeSource: Hashable, Sendable {
    case scraper(id: String)
    case stashBox(index: Int)

    var json: [String: JSONValue] {
        switch self {
        case .scraper(let id): return ["scraper_id": .string(id)]
        case .stashBox(let index): return ["stash_box_index": .int(index)]
        }
    }
}

/// 已安装的本地刮削器（`listScrapers`）。只关心它支持哪些刮削方式。
struct Scraper: Identifiable, Decodable, Sendable, Equatable {
    var id: String = ""
    var name: String = ""
    var sceneScrapes: [String] = []
    var performerScrapes: [String] = []

    private struct Capability: Decodable, Sendable {
        var supportedScrapes: [String] = []

        private enum CodingKeys: String, CodingKey {
            case supportedScrapes = "supported_scrapes"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            supportedScrapes = c.strings(.supportedScrapes)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, scene, performer
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        name = c.string(.name)
        let scene: Capability? = c.object(.scene)
        let performer: Capability? = c.object(.performer)
        sceneScrapes = scene?.supportedScrapes ?? []
        performerScrapes = performer?.supportedScrapes ?? []
    }

    init(id: String = "", name: String = "", sceneScrapes: [String] = [], performerScrapes: [String] = []) {
        self.id = id
        self.name = name
        self.sceneScrapes = sceneScrapes
        self.performerScrapes = performerScrapes
    }

    func supports(_ kind: ScrapeKind) -> [String] {
        switch kind {
        case .scene: return sceneScrapes
        case .performer: return performerScrapes
        case .studio: return []
        }
    }

    func supportsFragment(_ kind: ScrapeKind) -> Bool {
        supports(kind).contains("FRAGMENT")
    }

    func supportsName(_ kind: ScrapeKind) -> Bool {
        supports(kind).contains("NAME")
    }
}

/// 服务端配置的 Stash-box 端点。数组顺序即 `stash_box_index`。
struct StashBox: Identifiable, Sendable, Equatable {
    var name: String = ""
    var endpoint: String = ""

    var id: String { endpoint.isEmpty ? name : endpoint }
    var displayName: String { name.isEmpty ? "Stash-box" : name }

    init(name: String = "", endpoint: String = "") {
        self.name = name
        self.endpoint = endpoint
    }
}

/// 刮削候选里的标签。`stored_id` 非空表示库里已有同名实体，写回时直接复用。
struct ScrapedTag: Decodable, Sendable, Equatable, Hashable {
    var storedID: String = ""
    var name: String = ""

    private enum CodingKeys: String, CodingKey {
        case storedID = "stored_id"
        case name
    }

    init(storedID: String = "", name: String = "") {
        self.storedID = storedID
        self.name = name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        storedID = c.string(.storedID)
        name = c.string(.name)
    }
}

/// 刮削候选里的工作室。
struct ScrapedStudio: Decodable, Sendable, Equatable, Hashable {
    var storedID: String = ""
    var name: String = ""
    var urls: [String] = []
    var image: String = ""

    private enum CodingKeys: String, CodingKey {
        case storedID = "stored_id"
        case name, urls, image
    }

    init(storedID: String = "", name: String = "", urls: [String] = [], image: String = "") {
        self.storedID = storedID
        self.name = name
        self.urls = urls
        self.image = image
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        storedID = c.string(.storedID)
        name = c.string(.name)
        urls = c.strings(.urls)
        image = c.string(.image)
    }
}

/// 演员刮削候选（字段全可选：外部刮削器经常只给两三个字段）。
struct ScrapedPerformer: Decodable, Sendable, Equatable {
    var storedID: String = ""
    var name: String = ""
    var disambiguation: String = ""
    /// 逗号分隔的别名字符串（0.31.1 `ScrapedPerformer.aliases`），写回时拆成 `alias_list`。
    var aliases: String = ""
    var birthdate: String = ""
    var gender: String = ""
    var country: String = ""
    var ethnicity: String = ""
    var hairColor: String = ""
    var eyeColor: String = ""
    var height: String = ""
    var weight: String = ""
    var measurements: String = ""
    var fakeTits: String = ""
    var tattoos: String = ""
    var piercings: String = ""
    var careerStart: String = ""
    var careerEnd: String = ""
    var details: String = ""
    var urls: [String] = []
    var images: [String] = []
    var tags: [ScrapedTag] = []

    private enum CodingKeys: String, CodingKey {
        case storedID = "stored_id"
        case name, disambiguation, aliases, birthdate, gender, country, ethnicity
        case height, weight, measurements, details, urls, images, tags
        case hairColor = "hair_color"
        case eyeColor = "eye_color"
        case fakeTits = "fake_tits"
        case tattoos, piercings
        case careerStart = "career_start"
        case careerEnd = "career_end"
    }

    init(
        storedID: String = "",
        name: String = "",
        disambiguation: String = "",
        aliases: String = "",
        birthdate: String = "",
        gender: String = "",
        country: String = "",
        ethnicity: String = "",
        hairColor: String = "",
        eyeColor: String = "",
        height: String = "",
        weight: String = "",
        measurements: String = "",
        fakeTits: String = "",
        tattoos: String = "",
        piercings: String = "",
        careerStart: String = "",
        careerEnd: String = "",
        details: String = "",
        urls: [String] = [],
        images: [String] = [],
        tags: [ScrapedTag] = []
    ) {
        self.storedID = storedID
        self.name = name
        self.disambiguation = disambiguation
        self.aliases = aliases
        self.birthdate = birthdate
        self.gender = gender
        self.country = country
        self.ethnicity = ethnicity
        self.hairColor = hairColor
        self.eyeColor = eyeColor
        self.height = height
        self.weight = weight
        self.measurements = measurements
        self.fakeTits = fakeTits
        self.tattoos = tattoos
        self.piercings = piercings
        self.careerStart = careerStart
        self.careerEnd = careerEnd
        self.details = details
        self.urls = urls
        self.images = images
        self.tags = tags
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        storedID = c.string(.storedID)
        name = c.string(.name)
        disambiguation = c.string(.disambiguation)
        aliases = c.string(.aliases)
        birthdate = c.string(.birthdate)
        gender = c.string(.gender)
        country = c.string(.country)
        ethnicity = c.string(.ethnicity)
        hairColor = c.string(.hairColor)
        eyeColor = c.string(.eyeColor)
        height = c.string(.height)
        weight = c.string(.weight)
        measurements = c.string(.measurements)
        fakeTits = c.string(.fakeTits)
        tattoos = c.string(.tattoos)
        piercings = c.string(.piercings)
        careerStart = c.string(.careerStart)
        careerEnd = c.string(.careerEnd)
        details = c.string(.details)
        urls = c.strings(.urls)
        images = c.strings(.images)
        tags = c.objects(.tags)
    }

    var careerText: String {
        [careerStart, careerEnd].filter { !$0.isEmpty }.joined(separator: " - ")
    }
}

/// 短片刮削候选。
struct ScrapedScene: Decodable, Sendable, Equatable {
    var title: String = ""
    var details: String = ""
    var date: String = ""
    var duration: Int = 0
    var urls: [String] = []
    var image: String = ""
    var studio: ScrapedStudio?
    var performers: [ScrapedPerformer] = []
    var tags: [ScrapedTag] = []

    private enum CodingKeys: String, CodingKey {
        case title, details, date, duration, urls, image, studio, performers, tags
    }

    init(
        title: String = "",
        details: String = "",
        date: String = "",
        duration: Int = 0,
        urls: [String] = [],
        image: String = "",
        studio: ScrapedStudio? = nil,
        performers: [ScrapedPerformer] = [],
        tags: [ScrapedTag] = []
    ) {
        self.title = title
        self.details = details
        self.date = date
        self.duration = duration
        self.urls = urls
        self.image = image
        self.studio = studio
        self.performers = performers
        self.tags = tags
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.string(.title)
        details = c.string(.details)
        date = c.string(.date)
        duration = c.int(.duration)
        urls = c.strings(.urls)
        image = c.string(.image)
        studio = c.object(.studio)
        performers = c.objects(.performers)
        tags = c.objects(.tags)
    }
}
