import Foundation

/// 面向 UI 的错误类型：只带可以展示的信息，release 下不渲染原始异常文本。
enum StashError: LocalizedError, Sendable, Equatable {
    /// 地址格式不合法（缺协议、端口写错等）
    case invalidURL(String)
    /// 连接失败 / 超时 / 断网
    case transport(String)
    /// 非 200；detail 已尽力从 GraphQL errors 或 body 摘要中提取
    case http(status: Int, detail: String)
    /// HTTP 200 但 errors 非空
    case graphQL(messages: [String])
    /// 服务端明确回了「not implemented」：当前 Stash 版本不支持该操作，换地址也没用
    case notImplemented(String)
    /// 请求成功但结果不符合业务预期（例如变更返回 null）
    case server(String)
    /// 200 且无数据
    case empty
    /// 结构不符（多半是 Stash 版本字段差异）
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL(let value):
            return "地址无效：\(value)"
        case .transport(let detail):
            return "连接失败：\(detail)"
        case .http(let status, let detail):
            return detail.isEmpty ? "HTTP \(status)" : "HTTP \(status)：\(detail)"
        case .graphQL(let messages):
            return messages.joined(separator: "；")
        case .notImplemented(let feature):
            return "当前 Stash 版本不支持该功能：\(feature)"
        case .server(let detail):
            return detail
        case .empty:
            return "服务端没有返回数据"
        case .decoding(let detail):
            return "返回结构不符：\(detail)"
        }
    }

    /// 401 / 403 单独识别，登录页要给出「密钥不对」而不是「连接失败」。
    var isUnauthorized: Bool {
        if case .http(let status, _) = self { return status == 401 || status == 403 }
        return false
    }

    /// 只有链路层失败（超时 / 连不上）与 5xx 才值得换另一条地址重试。
    /// 业务错误（401、GraphQL errors、解码失败、版本不支持）换地址也没用，
    /// 与 Flutter 版 `isConnectivity` 的口径一致。
    var allowsAlternativeAddress: Bool {
        switch self {
        case .transport:
            return true
        case .http(let status, _):
            return status >= 500
        default:
            return false
        }
    }
}
