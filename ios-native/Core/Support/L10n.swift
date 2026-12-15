import Foundation

/// 轻量文案层：以中文原文为键，运行时按当前语言查表。
///
/// 与 Flutter 版 `l10n.dart` 同一套约定：查不到就原样返回中文，保证分批接入
/// 不会出现空文本。M6 先覆盖设置、锁屏、网络日志、诊断与标签页；
/// 全量 695 条 × 3 语言的 String Catalog 在 M7 做。
enum L10n {
    /// 偏好 → 实际生效的语言代码。`system` 时按设备语言，非中 / 日回落英文
    /// （与 Flutter 的 `effectiveCode` 一致）。
    static func effectiveCode(
        _ preference: AppLanguage,
        deviceLanguageCode: String = Locale.current.language.languageCode?.identifier ?? "en"
    ) -> String {
        switch preference {
        case .zh: return "zh"
        case .en: return "en"
        case .ja: return "ja"
        case .system:
            let code = deviceLanguageCode.lowercased()
            return (code == "zh" || code == "ja") ? code : "en"
        }
    }

    static func t(_ source: String, _ preference: AppLanguage) -> String {
        switch effectiveCode(preference) {
        case "zh": return source
        case "ja": return ja[source] ?? source
        default: return en[source] ?? source
        }
    }

    /// 语言选择器里的名字：三种语言用自己的写法，`system` 跟随界面语言翻译。
    static func languageName(_ language: AppLanguage, preference: AppLanguage) -> String {
        if language == .system { return t("跟随系统", preference) }
        return language.nativeName
    }

    // MARK: - 文案表

    private static let en: [String: String] = [
        // 通用
        "设置": "Settings",
        "短片": "Scenes",
        "收藏": "Favorites",
        "资料库": "Library",
        "取消": "Cancel",
        "完成": "Done",
        "重试": "Retry",
        "刷新": "Refresh",
        "清空": "Clear",
        "复制全部": "Copy All",
        "关闭": "Close",
        "语言切换立即生效；未收录的文案暂时保留中文。":
            "Language changes apply immediately; untranslated text stays in Chinese for now.",
        "未填写内网地址": "No LAN address",
        "这两个值在启动时载入，冷启动不会回落到默认值。":
            "Loaded at launch; a cold start won't fall back to defaults.",
        "左滑删除会同时清掉该档案在钥匙串里的 API Key。":
            "Swipe to delete also removes the profile's API key from the keychain.",
        "扫描 / 生成 / 清理任务与进度、已安装插件、削刮器包的查看与安装。安装包后会自动重载削刮器，不必重启容器。":
            "Scan / generate / clean tasks with progress, installed plugins, and scraper packages. Installing a package reloads scrapers automatically.",
        "按 phash 距离与时长差查找疑似重复短片，组内保留一个并合并其余；合并后源条目从库中移除。":
            "Finds likely duplicates by pHash distance and duration, keeps one per group and merges the rest.",
        "诊断看版本 / 地址 / 延迟；日志记录每次请求的状态与耗时（不含 API Key）。":
            "Diagnostics shows version, address and latency; the log records status and timing for each request (no API key).",
        "本地存储不可用": "Local storage unavailable",
        "档案文件或钥匙串写入失败，API Key 可能未安全保存。功能可用，但建议检查设备是否设置了锁屏密码。":
            "Writing the profile file or keychain failed; the API key may not be stored securely. Check that the device has a passcode.",

        // 外观与语言
        "外观": "Appearance",
        "主题": "Theme",
        "跟随系统": "System",
        "浅色": "Light",
        "深色": "Dark",
        "语言": "Language",

        // 隐私
        "隐私": "Privacy",
        "安全模式": "Safe Mode",
        "缩略图打码，长按可临时查看": "Blur thumbnails; long-press to reveal",
        "已打码，长按查看": "Blurred. Long-press to reveal",
        "生物识别锁": "Biometric Lock",
        "启动 App 与回到前台时需 Face ID / 指纹验证":
            "Requires Face ID / fingerprint at launch and when returning",
        "此设备不支持生物识别": "Biometrics are unavailable on this device",
        "立即锁定": "Lock Now",
        "立即锁定会清掉本次会话的解锁状态，回到前台需要重新验证。":
            "Lock Now clears this session's unlock; you'll be asked again when you return.",

        // 网络与工具
        "网络": "Network",
        "请求超时": "Request Timeout",
        "整体超时": "Resource Timeout",
        "服务器档案": "Server Profiles",
        "媒体库工具": "Library Tools",
        "Stash 服务端": "Stash Server",
        "排查": "Troubleshooting",
        "关于": "About",
        "版本": "Version",
        "构建": "Build",
        "重复短片去重": "Duplicate Scenes",
        "连接诊断": "Connection Diagnostics",
        "网络诊断": "Network Diagnostics",
        "网络日志": "Network Log",
        "Stash 任务": "Stash Tasks",
        "插件": "Plugins",
        "削刮器包": "Scraper Packages",

        // 网络日志
        "暂无网络日志": "No network log entries",
        "日志已复制": "Log copied",
        "正在读取…": "Loading…",
        "发出请求后这里会记录状态与耗时。":
            "Requests will appear here with status and duration.",
        "已锁定": "Locked",

        // 诊断
        "当前档案": "Current Profile",
        "生效地址": "Active Address",
        "生效 URL": "Active URL",
        "选路结论": "Routing",
        "地址探测": "Address Probe",
        "内网地址": "LAN",
        "外网地址": "WAN",
        "服务端": "Server",
        "Stash 版本": "Stash Version",
        "连接状态": "Connection",
        "正在读取版本…": "Reading version…",
        "重新检测": "Check Again",
        "重新诊断": "Run Diagnostics",
        "登录与会话": "Login & Session",
        "钥匙串": "Keychain",
        "可用": "Available",
        "未配置": "Not configured",
        "档案": "Profile",
        "连续失败": "Consecutive failures",
        "没有选中档案": "No profile selected",
        "尚未连接": "Not connected yet",
        "不可用（已降级）": "Unavailable (degraded)",
        "诊断": "Diagnostics",
        "（未配置）": "(not configured)",
        "（未检测）": "(not checked)",
        "不可达": "Unreachable",

        // 锁屏
        "验证您的身份以解锁 Stash": "Verify your identity to unlock Stash",
        "使用面容或指纹解锁": "Unlock with Face ID or fingerprint",
        "面容 / 指纹解锁": "Unlock",
        "无法验证": "Unavailable",
        "验证失败，请重试": "Verification failed. Try again.",
        "无法验证？关闭锁屏保护并进入": "Can't verify? Disable the lock and enter",
        "无法验证身份？": "Can't verify your identity?",
        "继续将关闭面容解锁保护并直接进入应用，下次启动不再要求验证。可在「设置 → 隐私」中重新开启。":
            "This turns off the biometric lock and enters the app. You can re-enable it in Settings → Privacy.",
        "关闭保护并进入": "Disable and Enter",
        "未检测到可用的面容或指纹：请检查系统生物识别设置及本 App 的权限":
            "No Face ID or fingerprint detected. Check the system biometric settings and this app's permissions.",
        "解锁": "Unlocked"
    ]

    private static let ja: [String: String] = [
        "设置": "設定",
        "短片": "シーン",
        "收藏": "お気に入り",
        "资料库": "ライブラリ",
        "取消": "キャンセル",
        "完成": "完了",
        "重试": "再試行",
        "刷新": "更新",
        "清空": "クリア",
        "复制全部": "すべてコピー",
        "关闭": "閉じる",
        "语言切换立即生效；未收录的文案暂时保留中文。":
            "言語の変更はすぐ反映されます。未収録の文言は中国語のままです。",
        "未填写内网地址": "内網アドレス未設定",
        "这两个值在启动时载入，冷启动不会回落到默认值。":
            "起動時に読み込まれ、コールドスタートでも既定値に戻りません。",
        "左滑删除会同时清掉该档案在钥匙串里的 API Key。":
            "左スワイプで削除すると、キーチェーン内の API キーも削除されます。",
        "扫描 / 生成 / 清理任务与进度、已安装插件、削刮器包的查看与安装。安装包后会自动重载削刮器，不必重启容器。":
            "スキャン / 生成 / クリーンと進捗、導入済みプラグイン、スクレイパーパッケージの確認と導入。導入後は自動で再読み込みします。",
        "按 phash 距离与时长差查找疑似重复短片，组内保留一个并合并其余；合并后源条目从库中移除。":
            "pHash 距離と再生時間差で重複候補を探し、グループごとに 1 件を残して統合します。",
        "诊断看版本 / 地址 / 延迟；日志记录每次请求的状态与耗时（不含 API Key）。":
            "診断ではバージョン / アドレス / 遅延を、ログでは各リクエストの状態と所要時間を確認できます（API キーは含みません）。",
        "本地存储不可用": "ローカルストレージが利用できません",
        "档案文件或钥匙串写入失败，API Key 可能未安全保存。功能可用，但建议检查设备是否设置了锁屏密码。":
            "プロファイルまたはキーチェーンへの書き込みに失敗しました。API キーが安全に保存されていない可能性があります。",

        "外观": "外観",
        "主题": "テーマ",
        "跟随系统": "システム",
        "浅色": "ライト",
        "深色": "ダーク",
        "语言": "言語",

        "隐私": "プライバシー",
        "安全模式": "セーフモード",
        "缩略图打码，长按可临时查看": "サムネイルをぼかす（長押しで表示）",
        "已打码，长按查看": "ぼかし中（長押しで表示）",
        "生物识别锁": "生体認証ロック",
        "启动 App 与回到前台时需 Face ID / 指纹验证":
            "起動時と復帰時に Face ID / 指紋認証が必要",
        "此设备不支持生物识别": "このデバイスは生体認証に未対応です",
        "立即锁定": "今すぐロック",
        "立即锁定会清掉本次会话的解锁状态，回到前台需要重新验证。":
            "今すぐロックすると今回のセッションの解除状態が消え、復帰時に再認証が必要です。",

        "网络": "ネットワーク",
        "请求超时": "リクエストタイムアウト",
        "整体超时": "全体タイムアウト",
        "服务器档案": "サーバープロファイル",
        "媒体库工具": "ライブラリツール",
        "Stash 服务端": "Stash サーバー",
        "排查": "トラブルシュート",
        "关于": "バージョン情報",
        "版本": "バージョン",
        "构建": "ビルド",
        "重复短片去重": "重複シーンの整理",
        "连接诊断": "接続診断",
        "网络诊断": "ネットワーク診断",
        "网络日志": "ネットワークログ",
        "Stash 任务": "Stash タスク",
        "插件": "プラグイン",
        "削刮器包": "スクレイパーパッケージ",

        "暂无网络日志": "ネットワークログはありません",
        "日志已复制": "ログをコピーしました",
        "正在读取…": "読み込み中…",
        "发出请求后这里会记录状态与耗时。":
            "リクエストの状態と所要時間がここに記録されます。",
        "已锁定": "ロック中",

        "当前档案": "現在のプロファイル",
        "生效地址": "有効なアドレス",
        "生效 URL": "有効な URL",
        "选路结论": "経路選択",
        "地址探测": "アドレス計測",
        "内网地址": "内網アドレス",
        "外网地址": "外網アドレス",
        "服务端": "サーバー",
        "Stash 版本": "Stash バージョン",
        "连接状态": "接続状態",
        "正在读取版本…": "バージョンを取得中…",
        "重新检测": "再検出",
        "重新诊断": "再診断",
        "登录与会话": "ログインとセッション",
        "钥匙串": "キーチェーン",
        "可用": "利用可",
        "未配置": "未設定",
        "档案": "プロファイル",
        "连续失败": "連続失敗",
        "没有选中档案": "プロファイルが選択されていません",
        "尚未连接": "未接続",
        "不可用（已降级）": "利用不可（縮退）",
        "诊断": "診断",
        "（未配置）": "（未設定）",
        "（未检测）": "（未検出）",
        "不可达": "到達不可",

        "验证您的身份以解锁 Stash": "Stash のロックを解除するため本人確認を行います",
        "使用面容或指纹解锁": "Face ID または指紋でロック解除",
        "面容 / 指纹解锁": "ロック解除",
        "无法验证": "認証できません",
        "验证失败，请重试": "認証に失敗しました。再試行してください。",
        "无法验证？关闭锁屏保护并进入": "認証できない場合はロックを無効にして開く",
        "无法验证身份？": "本人確認ができませんか？",
        "继续将关闭面容解锁保护并直接进入应用，下次启动不再要求验证。可在「设置 → 隐私」中重新开启。":
            "生体認証ロックを無効にしてアプリを開きます。設定 → プライバシー で再度有効にできます。",
        "关闭保护并进入": "無効にして開く",
        "未检测到可用的面容或指纹：请检查系统生物识别设置及本 App 的权限":
            "利用できる Face ID / 指紋がありません。システムの生体認証設定と本アプリの権限を確認してください。",
        "解锁": "ロック解除済み"
    ]
}
