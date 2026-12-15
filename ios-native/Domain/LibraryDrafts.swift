import Foundation

/// 演员表单草稿（新建 / 编辑共用）。
///
/// 写回语义与 Flutter 的 `PerformerForm._changedInput` 一致：
/// - 新建：跳过空字符串 / 0 / false / 空数组，只提交用户真正填了的字段；
/// - 编辑：只提交与进入页面时不同的字段，**清空字段会提交空串 / 空数组**，
///   服务端真的会变空（不是「非空才提交」）。
struct PerformerDraft: Sendable, Equatable {
    /// 提交顺序固定，便于对照抓包与单测。
    static let keys = [
        "name", "disambiguation", "alias_list", "gender", "birthdate", "death_date",
        "country", "ethnicity", "height_cm", "weight", "measurements", "fake_tits",
        "penis_length", "circumcised", "eye_color", "hair_color", "career_start",
        "career_end", "tattoos", "piercings", "urls", "details", "favorite",
        "ignore_auto_tag", "tag_ids", "rating100"
    ]

    var name = ""
    var disambiguation = ""
    /// 每行一个；也接受中英文逗号分隔。
    var aliasText = ""
    var gender = ""
    var birthdate = ""
    var deathDate = ""
    var country = ""
    var ethnicity = ""
    var heightText = ""
    var weightText = ""
    var measurements = ""
    var fakeTits = ""
    var penisText = ""
    var circumcised = ""
    var eyeColor = ""
    var hairColor = ""
    var careerStart = ""
    var careerEnd = ""
    var tattoos = ""
    var piercings = ""
    /// 每行一个 URL。
    var urlsText = ""
    var details = ""
    var favorite = false
    var ignoreAutoTag = false
    var tagIDs: Set<String> = []
    var rating100 = 0

    /// 服务端只有旧字段 `career_length` 时用于提示（不参与写回）。
    var legacyCareerLength = ""

    /// 进入页面时的快照；新建时为空，由 `input(isNew:)` 走另一套规则。
    private(set) var original: [String: JSONValue] = [:]

    init() {}

    init(performer p: Performer) {
        self.init()
        name = p.name
        disambiguation = p.disambiguation
        aliasText = p.aliasList.joined(separator: "\n")
        gender = p.gender
        birthdate = p.birthdate
        deathDate = p.deathDate
        country = p.country
        ethnicity = p.ethnicity
        heightText = p.heightCm > 0 ? "\(p.heightCm)" : ""
        weightText = p.weight > 0 ? "\(p.weight)" : ""
        measurements = p.measurements
        fakeTits = p.fakeTits
        penisText = p.penisLength > 0 ? String(format: "%.1f", p.penisLength) : ""
        circumcised = p.circumcised
        eyeColor = p.eyeColor
        hairColor = p.hairColor
        careerStart = p.careerStart
        careerEnd = p.careerEnd
        tattoos = p.tattoos
        piercings = p.piercings
        urlsText = p.urls.joined(separator: "\n")
        details = p.details
        favorite = p.favorite
        ignoreAutoTag = p.ignoreAutoTag
        tagIDs = Set(p.tags.map(\.id))
        rating100 = p.rating100
        legacyCareerLength = p.careerLength
        original = snapshot()
    }

    /// 与 Flutter 的 `_lines` 同口径：逗号 / 顿号 / 换行都算分隔符。
    static func lines(_ raw: String) -> [String] {
        raw
            .split(whereSeparator: { $0 == "," || $0 == "、" || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    /// 当前表单值。键名与 `PerformerCreateInput` / `PerformerUpdateInput` 一致。
    func snapshot() -> [String: JSONValue] {
        [
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines)),
            "disambiguation": .string(disambiguation.trimmingCharacters(in: .whitespacesAndNewlines)),
            "alias_list": .array(Self.lines(aliasText).map { .string($0) }),
            "gender": .string(gender),
            "birthdate": .string(birthdate.trimmingCharacters(in: .whitespacesAndNewlines)),
            "death_date": .string(deathDate.trimmingCharacters(in: .whitespacesAndNewlines)),
            "country": .string(country.trimmingCharacters(in: .whitespacesAndNewlines)),
            "ethnicity": .string(ethnicity.trimmingCharacters(in: .whitespacesAndNewlines)),
            "height_cm": .int(Int(heightText.trimmingCharacters(in: .whitespaces)) ?? 0),
            "weight": .int(Int(weightText.trimmingCharacters(in: .whitespaces)) ?? 0),
            "measurements": .string(measurements.trimmingCharacters(in: .whitespacesAndNewlines)),
            "fake_tits": .string(fakeTits.trimmingCharacters(in: .whitespacesAndNewlines)),
            "penis_length": .double(Double(penisText.trimmingCharacters(in: .whitespaces)) ?? 0),
            "circumcised": .string(circumcised),
            "eye_color": .string(eyeColor.trimmingCharacters(in: .whitespacesAndNewlines)),
            "hair_color": .string(hairColor.trimmingCharacters(in: .whitespacesAndNewlines)),
            "career_start": .string(careerStart.trimmingCharacters(in: .whitespacesAndNewlines)),
            "career_end": .string(careerEnd.trimmingCharacters(in: .whitespacesAndNewlines)),
            "tattoos": .string(tattoos.trimmingCharacters(in: .whitespacesAndNewlines)),
            "piercings": .string(piercings.trimmingCharacters(in: .whitespacesAndNewlines)),
            "urls": .array(Self.lines(urlsText).map { .string($0) }),
            "details": .string(details.trimmingCharacters(in: .whitespacesAndNewlines)),
            "favorite": .bool(favorite),
            "ignore_auto_tag": .bool(ignoreAutoTag),
            "tag_ids": .array(tagIDs.sorted().map { .string($0) }),
            "rating100": .int(rating100)
        ]
    }

    /// 差异字段。不含 `id`，由 `updatePerformer(id:fields:)` 补。
    func input(isNew: Bool) -> [String: JSONValue] {
        let current = snapshot()
        var result: [String: JSONValue] = [:]
        for key in Self.keys {
            guard let value = current[key] else { continue }
            if isNew {
                if Self.isEmpty(value) { continue }
            } else if value == original[key] {
                continue
            }
            result[key] = value
        }
        return result
    }

    var hasChanges: Bool { !input(isNew: false).isEmpty }

    /// 折叠组标题上的「N 项」计数（空组显示「空」）。
    static func filledCount(_ values: [JSONValue]) -> Int {
        values.filter { !isEmpty($0) }.count
    }

    static func isEmpty(_ value: JSONValue) -> Bool {
        switch value {
        case .string(let text): return text.isEmpty
        case .int(let number): return number == 0
        case .double(let number): return number == 0
        case .bool(let flag): return !flag
        case .array(let items): return items.isEmpty
        case .object(let dict): return dict.isEmpty
        case .null: return true
        }
    }
}

/// 演员表单与详情共用的枚举（值与 Flutter 的 `kGenderOptions` /
/// `kCircumcisedOptions` 一致，直接作为 GraphQL 枚举字符串提交）。
enum PerformerEnums {
    struct Option: Identifiable, Hashable, Sendable {
        let key: String
        let label: String
        var id: String { key }
    }

    static let genders: [Option] = [
        Option(key: "FEMALE", label: "女性"),
        Option(key: "MALE", label: "男性"),
        Option(key: "TRANSGENDER_MALE", label: "跨性别男性"),
        Option(key: "TRANSGENDER_FEMALE", label: "跨性别女性"),
        Option(key: "INTERSEX", label: "双性人"),
        Option(key: "NON_BINARY", label: "非二元")
    ]

    static let circumcised: [Option] = [
        Option(key: "CUT", label: "已环切"),
        Option(key: "UNCUT", label: "未环切")
    ]

    static func label(_ options: [Option], _ value: String) -> String {
        options.first { $0.key == value }?.label ?? value
    }
}

/// 工作室表单草稿。
///
/// `parent_id` 单独处理：清空上级要传 `null`，传空字符串服务端会当成非法 ID。
struct StudioDraft: Sendable, Equatable {
    static let keys = [
        "name", "aliases", "urls", "details", "rating100", "favorite",
        "ignore_auto_tag", "tag_ids"
    ]

    var name = ""
    /// 每行一个。
    var aliasText = ""
    /// 每行一个 URL。
    var urlsText = ""
    var details = ""
    var parentID = ""
    var rating100 = 0
    var favorite = false
    var ignoreAutoTag = false
    var tagIDs: Set<String> = []

    private(set) var original: [String: JSONValue] = [:]
    private(set) var originalParentID = ""

    init() {}

    init(studio s: Studio) {
        self.init()
        name = s.name
        aliasText = s.aliases.joined(separator: "\n")
        urlsText = s.urls.joined(separator: "\n")
        details = s.details
        parentID = s.parentID
        rating100 = s.rating100
        favorite = s.favorite
        ignoreAutoTag = s.ignoreAutoTag
        tagIDs = Set(s.tags.map(\.id))
        original = snapshot()
        originalParentID = s.parentID
    }

    func snapshot() -> [String: JSONValue] {
        [
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines)),
            "aliases": .array(PerformerDraft.lines(aliasText).map { .string($0) }),
            "urls": .array(PerformerDraft.lines(urlsText).map { .string($0) }),
            "details": .string(details.trimmingCharacters(in: .whitespacesAndNewlines)),
            "rating100": .int(rating100),
            "favorite": .bool(favorite),
            "ignore_auto_tag": .bool(ignoreAutoTag),
            "tag_ids": .array(tagIDs.sorted().map { .string($0) })
        ]
    }

    /// 差异字段；不含 `id`。
    func input(isNew: Bool) -> [String: JSONValue] {
        let current = snapshot()
        var result: [String: JSONValue] = [:]
        for key in Self.keys {
            guard let value = current[key] else { continue }
            if isNew {
                if PerformerDraft.isEmpty(value) { continue }
            } else if value == original[key] {
                continue
            }
            result[key] = value
        }
        if isNew {
            if !parentID.isEmpty { result["parent_id"] = .string(parentID) }
        } else if parentID != originalParentID {
            result["parent_id"] = parentID.isEmpty ? .null : .string(parentID)
        }
        return result
    }
}

/// 集合表单草稿。
///
/// 与演员 / 工作室不同，Flutter 的集合编辑**整份提交**（不是差异），
/// 新建时只带非空字段；这里保持同一写回语义。
struct GroupDraft: Sendable, Equatable {
    var name = ""
    var date = ""
    var aliasText = ""
    var director = ""
    /// 每行一个 URL。
    var urlsText = ""
    var synopsis = ""
    var rating100 = 0
    var studioID = ""
    var tagIDs: Set<String> = []

    init() {}

    init(group g: SceneGroup) {
        name = g.name
        date = g.date
        aliasText = g.aliases
        director = g.director
        urlsText = g.urls.joined(separator: "\n")
        synopsis = g.synopsis
        rating100 = g.rating100
        studioID = g.studio?.id ?? ""
        tagIDs = Set(g.tags.map(\.id))
    }

    /// 新建：跳过未填写的字段。
    func createFields() -> [String: JSONValue] {
        var fields: [String: JSONValue] = [
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines))
        ]
        let trimmedDate = date.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAlias = aliasText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedDirector = director.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSynopsis = synopsis.trimmingCharacters(in: .whitespacesAndNewlines)
        let urls = PerformerDraft.lines(urlsText)
        if !trimmedDate.isEmpty { fields["date"] = .string(trimmedDate) }
        if !trimmedAlias.isEmpty { fields["aliases"] = .string(trimmedAlias) }
        if !trimmedDirector.isEmpty { fields["director"] = .string(trimmedDirector) }
        if !trimmedSynopsis.isEmpty { fields["synopsis"] = .string(trimmedSynopsis) }
        if !urls.isEmpty { fields["urls"] = .array(urls.map { .string($0) }) }
        if rating100 > 0 { fields["rating100"] = .int(rating100) }
        if !studioID.isEmpty { fields["studio_id"] = .string(studioID) }
        if !tagIDs.isEmpty { fields["tag_ids"] = .array(tagIDs.sorted().map { .string($0) }) }
        return fields
    }

    /// 编辑：整份提交，空值即清空。
    func updateFields() -> [String: JSONValue] {
        [
            "name": .string(name.trimmingCharacters(in: .whitespacesAndNewlines)),
            "aliases": .string(aliasText.trimmingCharacters(in: .whitespacesAndNewlines)),
            "date": .string(date.trimmingCharacters(in: .whitespacesAndNewlines)),
            "director": .string(director.trimmingCharacters(in: .whitespacesAndNewlines)),
            "synopsis": .string(synopsis.trimmingCharacters(in: .whitespacesAndNewlines)),
            "urls": .array(PerformerDraft.lines(urlsText).map { .string($0) }),
            "rating100": .int(rating100),
            "studio_id": studioID.isEmpty ? .null : .string(studioID),
            "tag_ids": .array(tagIDs.sorted().map { .string($0) })
        ]
    }
}
