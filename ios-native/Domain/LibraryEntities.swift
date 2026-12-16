import Foundation

/// 标签。
struct Tag: Identifiable, Decodable, Sendable, Equatable, Hashable {
    var id: String = ""
    var name: String = ""

    init(id: String = "", name: String = "") {
        self.id = id
        self.name = name
    }

    private enum CodingKeys: String, CodingKey { case id, name }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        name = c.string(.name)
    }
}

/// 工作室。列表只回填精简字段，详情 / 编辑另有完整查询。
struct Studio: Identifiable, Decodable, Sendable, Equatable, Hashable {
    var id: String = ""
    var name: String = ""
    var imagePath: String = ""
    var rating100: Int = 0
    var sceneCount: Int = 0
    var imageCount: Int = 0
    var performerCount: Int = 0
    var favorite: Bool = false
    var parentID: String = ""
    var parentName: String = ""
    var childStudios: [Studio] = []
    var urls: [String] = []
    var aliases: [String] = []
    var details: String = ""
    var ignoreAutoTag: Bool = false
    var tags: [Tag] = []
    var createdAt: String = ""
    var updatedAt: String = ""

    init(id: String = "", name: String = "") {
        self.id = id
        self.name = name
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, rating100, favorite, urls, aliases, details, tags
        case imagePath = "image_path"
        case sceneCount = "scene_count"
        case imageCount = "image_count"
        case performerCount = "performer_count"
        case parentStudio = "parent_studio"
        case childStudios = "child_studios"
        case ignoreAutoTag = "ignore_auto_tag"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        name = c.string(.name)
        imagePath = c.string(.imagePath)
        rating100 = c.int(.rating100)
        sceneCount = c.int(.sceneCount)
        imageCount = c.int(.imageCount)
        performerCount = c.int(.performerCount)
        favorite = c.bool(.favorite)
        urls = c.strings(.urls)
        aliases = c.strings(.aliases)
        details = c.string(.details)
        ignoreAutoTag = c.bool(.ignoreAutoTag)
        tags = c.objects(.tags)
        createdAt = c.string(.createdAt)
        updatedAt = c.string(.updatedAt)
        childStudios = c.objects(.childStudios)
        if let parent: Studio = c.object(.parentStudio) {
            parentID = parent.id
            parentName = parent.name
        }
    }
}

/// 演员（对齐 Stash 0.31.1 `Performer`）。列表查询只回填精简字段，其余为空 / 0。
struct Performer: Identifiable, Decodable, Sendable, Equatable, Hashable {
    var id: String = ""
    var name: String = ""
    var disambiguation: String = ""
    /// 0.31.1 起别名为 `alias_list`（字符串数组）。
    var aliasList: [String] = []
    var imagePath: String = ""
    var gender: String = ""
    var birthdate: String = ""
    var deathDate: String = ""
    var ethnicity: String = ""
    var country: String = ""
    var eyeColor: String = ""
    var hairColor: String = ""
    var heightCm: Int = 0
    var weight: Int = 0
    var measurements: String = ""
    var fakeTits: String = ""
    var penisLength: Double = 0
    var circumcised: String = ""
    var careerStart: String = ""
    var careerEnd: String = ""
    var careerLength: String = ""
    var tattoos: String = ""
    var piercings: String = ""
    var urls: [String] = []
    var details: String = ""
    var rating100: Int = 0
    var favorite: Bool = false
    var ignoreAutoTag: Bool = false
    var sceneCount: Int = 0
    var imageCount: Int = 0
    var galleryCount: Int = 0
    var groupCount: Int = 0
    var oCounter: Int = 0
    var createdAt: String = ""
    var updatedAt: String = ""
    var tags: [Tag] = []

    init(id: String = "", name: String = "") {
        self.id = id
        self.name = name
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, disambiguation, birthdate, gender, country, ethnicity, urls
        case details, rating100, favorite, weight, measurements, tattoos, piercings, tags
        case aliasList = "alias_list"
        case imagePath = "image_path"
        case deathDate = "death_date"
        case eyeColor = "eye_color"
        case hairColor = "hair_color"
        case heightCm = "height_cm"
        case fakeTits = "fake_tits"
        case penisLength = "penis_length"
        case circumcised
        case careerStart = "career_start"
        case careerEnd = "career_end"
        case careerLength = "career_length"
        case ignoreAutoTag = "ignore_auto_tag"
        case sceneCount = "scene_count"
        case imageCount = "image_count"
        case galleryCount = "gallery_count"
        case groupCount = "group_count"
        case oCounter = "o_counter"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        name = c.string(.name)
        disambiguation = c.string(.disambiguation)
        aliasList = c.strings(.aliasList)
        imagePath = c.string(.imagePath)
        gender = c.string(.gender)
        birthdate = c.string(.birthdate)
        deathDate = c.string(.deathDate)
        ethnicity = c.string(.ethnicity)
        country = c.string(.country)
        eyeColor = c.string(.eyeColor)
        hairColor = c.string(.hairColor)
        heightCm = c.int(.heightCm)
        weight = c.int(.weight)
        measurements = c.string(.measurements)
        fakeTits = c.string(.fakeTits)
        penisLength = c.double(.penisLength)
        circumcised = c.string(.circumcised)
        careerStart = c.string(.careerStart)
        careerEnd = c.string(.careerEnd)
        careerLength = c.string(.careerLength)
        tattoos = c.string(.tattoos)
        piercings = c.string(.piercings)
        urls = c.strings(.urls)
        details = c.string(.details)
        rating100 = c.int(.rating100)
        favorite = c.bool(.favorite)
        ignoreAutoTag = c.bool(.ignoreAutoTag)
        sceneCount = c.int(.sceneCount)
        imageCount = c.int(.imageCount)
        galleryCount = c.int(.galleryCount)
        groupCount = c.int(.groupCount)
        oCounter = c.int(.oCounter)
        createdAt = c.string(.createdAt)
        updatedAt = c.string(.updatedAt)
        tags = c.objects(.tags)
    }

    /// 从业区间：优先 career_start / career_end，回退已废弃的 career_length。
    var careerText: String {
        if !careerStart.isEmpty || !careerEnd.isEmpty {
            return [careerStart, careerEnd].filter { !$0.isEmpty }.joined(separator: " - ")
        }
        return careerLength
    }

    /// 年龄：Stash 无此字段，按出生日期推算；已故则算到去世日期。
    var ageText: String { localizedAgeText(language: L10n.current) }

    /// 显式语言版本：导出与测试用，避免依赖全局 `L10n.current`。
    func localizedAgeText(language: AppLanguage) -> String {
        let isDead = PartialDate.parse(deathDate) != nil
        let text = PartialDate.ageText(
            birth: birthdate,
            reference: isDead ? deathDate : "",
            language: language
        )
        if text.isEmpty { return "" }
        return isDead ? L10n.t("{t}（去世时）", language, ["t": text]) : text
    }

    /// 拍摄时年龄：按短片拍摄日期推算；短片没填日期就退到去世日期，都没有则按当前日期。
    func ageAt(sceneDate: String, language: AppLanguage = L10n.current) -> String {
        if PartialDate.parse(sceneDate) != nil {
            return PartialDate.ageText(birth: birthdate, reference: sceneDate, language: language)
        }
        return PartialDate.ageText(
            birth: birthdate,
            reference: PartialDate.parse(deathDate) != nil ? deathDate : "",
            language: language
        )
    }
}

/// 集合（Stash 0.28+ 的 Group，取代旧的 Movie）。命名为 `SceneGroup` 避免遮蔽 SwiftUI.Group。
struct SceneGroup: Identifiable, Decodable, Sendable, Equatable, Hashable {
    var id: String = ""
    var name: String = ""
    var date: String = ""
    var rating100: Int = 0
    var duration: Int = 0
    var director: String = ""
    var synopsis: String = ""
    var aliases: String = ""
    var urls: [String] = []
    var frontImagePath: String = ""
    var studio: Studio?
    var tags: [Tag] = []
    var sceneCount: Int = 0

    init(id: String = "", name: String = "") {
        self.id = id
        self.name = name
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, date, rating100, duration, director, synopsis, aliases, urls
        case studio, tags
        case frontImagePath = "front_image_path"
        case sceneCount = "scene_count"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.string(.id)
        name = c.string(.name)
        date = c.string(.date)
        rating100 = c.int(.rating100)
        duration = c.int(.duration)
        director = c.string(.director)
        synopsis = c.string(.synopsis)
        aliases = c.string(.aliases)
        urls = c.strings(.urls)
        frontImagePath = c.string(.frontImagePath)
        studio = c.object(.studio)
        tags = c.objects(.tags)
        sceneCount = c.int(.sceneCount)
    }
}

/// 分页结果：`count` 必须是精确总数（合并搜索走 id 并集，不能把各路 count 相加）。
struct FindResult<Item: Sendable>: Sendable {
    var count: Int
    var items: [Item]

    init(count: Int, items: [Item]) {
        self.count = count
        self.items = items
    }
}

/// 筛选面板与编辑页共用的三份选项。
struct FilterOptions: Sendable {
    var studios: [Studio]
    var performers: [Performer]
    var tags: [Tag]

    init(studios: [Studio] = [], performers: [Performer] = [], tags: [Tag] = []) {
        self.studios = studios
        self.performers = performers
        self.tags = tags
    }
}

// MARK: - 部分日期与年龄

/// Stash 的日期允许只到年（2000）或只到月（2000-05），分隔符也可能是 `.` 或 `/`。
enum PartialDate {
    typealias Parts = (year: Int, month: Int?, day: Int?)

    static func parse(_ raw: String) -> Parts? {
        let pieces = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == "-" || $0 == "/" || $0 == "." })
            .map(String.init)
        guard !pieces.isEmpty, pieces.count <= 3, let year = Int(pieces[0]),
              year >= 1500, year <= 2100
        else { return nil }
        guard pieces.count > 1, let month = Int(pieces[1]), (1...12).contains(month) else {
            return (year, nil, nil)
        }
        guard pieces.count > 2, let day = Int(pieces[2]), (1...31).contains(day) else {
            return (year, month, nil)
        }
        return (year, month, day)
    }

    /// 出生与参照两端都精确到日才做「生日未到」的减一修正，否则只取年份差。
    static func ageText(
        birth: String,
        reference: String,
        language: AppLanguage = L10n.current
    ) -> String {
        guard let b = parse(birth) else { return "" }
        let r = parse(reference)
        let referenceYear = r?.year ?? Calendar.current.component(.year, from: .now)
        var age = referenceYear - b.year
        if let r, let rm = r.month, let rd = r.day, let bm = b.month, let bd = b.day {
            if rm < bm || (rm == bm && rd < bd) { age -= 1 }
        }
        return age < 0 ? "" : L10n.t("{age} 岁", language, ["age": age])
    }
}
