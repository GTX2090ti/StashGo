import Foundation

/// 批量识别的来源：本地刮削器或 Stash-box。
///
/// 与 Flutter 的 `identify_page._buildSources` 一致：这里传 `stash_box_endpoint`
/// （识别接口接受端点字符串），与单片刮削用的 `stash_box_index` 不是同一套。
enum IdentifySource: Hashable, Sendable {
    case scraper(id: String)
    case stashBox(endpoint: String)

    var json: JSONValue {
        switch self {
        case .scraper(let id):
            return .object(["scraper_id": .string(id)])
        case .stashBox(let endpoint):
            return .object(["stash_box_endpoint": .string(endpoint)])
        }
    }
}

/// 识别选项。默认值与 Flutter 相同：写封面、不写 organized
/// （本应用把 organized 当「收藏」，开着会让识别成功的短片全部进收藏）。
struct IdentifyOptions: Sendable, Equatable {
    var setCoverImage = true
    var setOrganized = false
    var skipMultipleMatches = true
    var skipSingleNamePerformers = true
}
