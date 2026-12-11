import Foundation

/// 地址规范化，对齐 Flutter 版 `normalizeBase`：
/// 去掉尾部斜杠；没写协议时补 `http://`。
enum URLNormalizer {
    static func base(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasSuffix("/") {
            value.removeLast()
        }
        guard !value.isEmpty else { return "" }
        if !value.lowercased().hasPrefix("http://"), !value.lowercased().hasPrefix("https://") {
            value = "http://" + value
        }
        return value
    }

    /// 拼 GraphQL 端点；路径前缀（如 `http://nas:9999/stash`）原样保留。
    static func graphQLEndpoint(_ raw: String) -> URL? {
        let base = base(raw)
        guard !base.isEmpty else { return nil }
        return URL(string: base + "/graphql")
    }

    /// 仅用于诊断展示：隐去端口后的主机，避免日志里出现完整内网信息。
    static func displayHost(_ raw: String) -> String {
        guard let url = URL(string: base(raw)), let host = url.host else { return raw }
        return url.port.map { "\(host):\($0)" } ?? host
    }
}
