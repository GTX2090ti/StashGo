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
}
