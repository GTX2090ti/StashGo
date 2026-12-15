import Foundation

/// 展示层格式化：只放纯函数，方便单测；文案暂时硬编码中文，M7 迁到 String Catalog。
enum Formatters {
    /// 文件大小：GB 两位、MB 一位、KB 零位，其余按字节。
    static func fileSize(_ bytes: Int) -> String {
        guard bytes > 0 else { return "" }
        let gb = 1024 * 1024 * 1024
        let mb = 1024 * 1024
        let kb = 1024
        if bytes >= gb { return String(format: "%.2f GB", Double(bytes) / Double(gb)) }
        if bytes >= mb { return String(format: "%.1f MB", Double(bytes) / Double(mb)) }
        if bytes >= kb { return String(format: "%.0f KB", Double(bytes) / Double(kb)) }
        return "\(bytes) B"
    }

    /// 时长：秒 → `H:MM:SS` / `M:SS`。
    static func duration(_ seconds: Double) -> String {
        guard seconds > 0 else { return "" }
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }

    /// ISO8601 → 可读（去掉 T / Z / +00:00，保留到分钟）。
    static func time(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        var text = raw
            .replacingOccurrences(of: "T", with: " ")
            .replacingOccurrences(of: "Z", with: "")
            .replacingOccurrences(of: "+00:00", with: "")
        if text.count > 16 { text = String(text.prefix(16)) }
        return text
    }

    /// 评分：Stash 内部 0~100，展示成 5 分制。
    static func rating(_ rating100: Int) -> String {
        guard rating100 > 0 else { return "" }
        return String(format: "%.1f / 5.0", Double(rating100) / 20)
    }

    /// 日期输入收敛为 `YYYY-MM-DD`：只保留数字并自动插连字符，
    /// 与 Flutter 的 `DateDashInputFormatter` 行为一致（输入 20261003 即 2026-10-03）。
    static func dashedDate(_ raw: String) -> String {
        let digits = raw.filter(\.isNumber)
        guard !digits.isEmpty else { return "" }
        let limited = String(digits.prefix(8))
        var out = ""
        for (index, char) in limited.enumerated() {
            if index == 4 || index == 6 { out.append("-") }
            out.append(char)
        }
        return out
    }
}
