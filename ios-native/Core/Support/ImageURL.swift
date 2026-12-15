import Foundation

/// 图片地址重写：相对路径拼基址；主机不一致时改写为「基址根 + 原路径」。
///
/// 与 Flutter 的 `rewriteImage` 同语义：Stash 的截图路径可能是相对路径，
/// 也可能带着上一次访问时的旧主机名。
enum ImageURL {
    static func rewrite(_ raw: String, base rawBase: String) -> String {
        guard !raw.isEmpty else { return raw }
        let base = URLNormalizer.base(rawBase)
        var out = raw
        let isAbsolute = out.lowercased().hasPrefix("http://") || out.lowercased().hasPrefix("https://")
        if !isAbsolute {
            guard !base.isEmpty else { return out }
            out = base + (out.hasPrefix("/") ? out : "/" + out)
        } else if !base.isEmpty {
            guard let rawURL = URL(string: out),
                  let baseURL = URL(string: base),
                  let rawHost = rawURL.host,
                  let baseHost = baseURL.host,
                  rawHost != baseHost
            else { return out }
            out = base + rawURL.path
            if let query = rawURL.query { out += "?" + query }
        }
        return out
    }

    static func url(_ raw: String, base: String) -> URL? {
        guard !raw.isEmpty else { return nil }
        return URL(string: rewrite(raw, base: base))
    }
}
