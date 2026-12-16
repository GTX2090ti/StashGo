# 架构设计（草案）

目标：一个可以在 iOS 26 上用系统能力做到「原生手感」的 Stash 客户端，同时把 Flutter 版踩过的坑在设计阶段就堵住。

## 1. 分层

```
App ──► Features ──► Data ──► Core
                      │         │
                      └──► Domain（模型，无依赖）
```

| 层 | 职责 | 禁止 |
|---|---|---|
| `Domain` | `Scene` / `Performer` / `Studio` / `Tag` / `Group` / `File` 等值类型 | 引用 SwiftUI、URLSession、Keychain |
| `Core` | GraphQL 编解码、网络、Keychain、文件、图片缓存、格式化 | 知道具体页面 |
| `Data` | `StashAPI`（40 个操作）、筛选选项缓存、任务队列 | 直接碰 UI 状态 |
| `Features` | 每个页面一个 `View` + `@Observable` 的 `Model` | 直接发原始 GraphQL 字符串 |
| `App` | 依赖装配、根路由、锁屏拦截 | 业务逻辑 |

依赖注入用 `Environment`：`App` 构造 `StashAPI` / `SettingsStore` / `ImageCache`，向下注入协议，测试时替换 mock。

## 2. GraphQL 客户端

Flutter 版的做法值得照抄的部分：**不写死字段**。它用 introspection 查 `mutationFields` / `inputFields`，按服务端实际支持的字段裁剪请求，从而同时兼容 0.31.x 的多个小版本。原生版沿用这个思路。

```swift
/// 一次 GraphQL 调用的「文档 + 变量」，动态拼装的结果可直接单测。
struct GraphQLRequest: Sendable, Equatable {
    let document: String
    let variables: [String: JSONValue]
}

/// 无状态传输层：一次 POST，不含选路与重试。
struct GraphQLTransport: Sendable {
    let session: URLSession

    func send<Response: Decodable & Sendable>(
        endpoint: URL,
        apiKey: String,
        query: String,
        variables: [String: JSONValue],
        as responseType: Response.Type,
        timeout: TimeInterval = 10
    ) async throws -> Response
}

/// 唯一出口：槽位、换槽冷却、introspection 缓存都在 actor 内。
actor StashAPI {
    func request<Response: Decodable & Sendable>(
        _ document: String,
        variables: [String: JSONValue] = [:],
        timeout: TimeInterval = 10
    ) async throws -> Response
}
```

要点：

- **端点**：单一 `POST {baseUrl}/graphql`，头部 `ApiKey: <key>`（对齐 Flutter 版，不用 Authorization）。
- **错误映射**：把 GraphQL `errors[]`、HTTP 状态、解码失败映射成 `StashError`（`.unauthorized` / `.notImplemented` / `.timeout` / `.decoding(message)` / `.server(message)`），UI 层只处理枚举，不解析原文。
- **裁剪缓存**：`mutationFields` / `inputFields(_:)` / `objectFields(_:)` 的探测结果按 `StashAPI` 实例缓存（换档案 / 改地址即随会话重建）；**这是 Flutter 版 1.7.1 修过的 bug**（每次 rebuild 都重发一次 introspection 请求），原生版在 `App` 装配时加载一次即可。
- **超时**：`URLSessionConfiguration.timeoutIntervalForRequest = 10s`、`...ForResource = 15s`，且**在 App 启动时从存储载入用户设置**，不放在内存默认值里（Flutter 版 1.2.14 的修复点）。
- **请求日志**：`NetLog` 环形缓冲区（最近 500 条，与 Flutter 版上限一致），诊断页与网络日志页可看方法、耗时、状态、错误摘要，不记 API Key。

## 3. 网络选路与自愈

Flutter 版实际实现的行为，原生版逐条对齐（**没有「双侧测速 / 自动选路」**——
Flutter 1.7.2 也没有，那是早先文档的臆测，已在此更正）：

- 每个档案有 `lanURL` 与 `wanURL` 两个 slot；当前生效 slot、最近一次切换原因与延迟写进诊断页，数字来自真实请求。
- **换槽重试**（`StashAPI.request`）：query 在链路层失败（`transport`）或 5xx 时换另一条地址重试一次，20 秒冷却避免来回横跳；mutation 永不重试。401 / GraphQL errors / 解码失败说明链路是通的，不换地址。
- **连接自愈**（`NetHealth`）：只统计链路层失败，连续 **2** 次触发一次，冷却 **20 秒**，成功一次清零。触发时 `AppContainer` 丢弃并重建 `URLSession`（连接池里吊死的连接会让新请求卡在等连接且不触发超时），同时向 `NetLog` 记一条「查询链路失败…重建会话」。
- 手动锁定地址时不自动切换，只在诊断页提示。

实现：`actor StashAPI` 持槽位与换槽冷却；`actor NetHealth` 只做计数与节流（注入时钟便于单测）；`AppContainer.api(for:)` 把 `health` 与「重建会话」回调注入每个 `StashAPI`。

## 4. 存储

| 数据 | 位置 | 说明 |
|---|---|---|
| 档案列表（名称、lan/wan 地址、地址前缀） | `Application Support/profiles.json` | 原子写（写临时文件 + `replaceItemAt`） |
| API Key | Keychain，`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` | 不出现在 JSON 里；删除档案时同步删条目 |
| 偏好（外观、语言、安全模式、生物锁、当前档案） | `UserDefaults` | 键名沿用 Flutter 版的语义（`safe_mode` / `language` 等），便于两版共存时对照 |
| 图片 | `URLCache` + 内存 LRU | 上限 200 MB，超出按 LRU 淘汰 |

**降级路径**：Keychain 写入失败（模拟器/企业环境偶发）时不阻塞登录，标记 `storageAvailable = false`，设置页显示「当前以非安全方式保存」——这不是可选项，Flutter 版正是靠它保证功能不坏。

**会话解锁标记**（`unlockedThisSession`）只存内存：冷启动必为未解锁；进后台时清掉，回前台要求重新验证；关闭生物锁时一并清掉。与 Flutter 的 `AppSettings.unlockedThisSession` 语义一致。

## 5. 并发与批量任务

Flutter 版 `BatchTaskCenter` 的语义要在 Swift 里重建成类型安全的版本。**并发口径以 Flutter 实现为准**（文档早先写的「6 路并发」与实现不符，已在此更正）：

- 队列串行出任务，一个任务跑完才出下一个；任务内部按操作类型分两种节奏：
  - **整批写入**（`bulkSceneUpdate`：收藏、评分、标签、演员、工作室、集合）：每 **100 个 id** 一块，逐块串行提交；
  - **逐条接口**（`sceneAddPlay`：批量标记已看）：每 **4 条** 一组并发（`withThrowingTaskGroup`）。
- **连续 3 块失败**才中止该任务，保留已选集合，不静默丢用户操作；成功一块即把连续失败计数清零。
- 支持取消（任务对象带 `cancelRequested`，每块开始前检查）、进度 `bump(done:failed:)`、完成后清理；已完成保留最近 20 条。
- UI 只读 `@Observable` 的 `BatchTaskCenter`，列表刷新由完成计数驱动（静默刷新 + 保持滚动位置）。

```swift
@MainActor @Observable
final class BatchTaskCenter {
    struct Entry: Identifiable {
        let id: UUID
        var title: String
        var done: Int
        var failed: Int
        var status: Status   // queued / running / done / aborted
    }
    func enqueue(
        title: String,
        total: Int,
        work: @escaping @Sendable (BatchContext) async -> Void
    ) -> UUID
    func cancel(_ id: UUID)
    func clearFinished()
}
```

## 6. 列表与图片

- 双排横版卡片：`LazyVGrid`（自适应列数，手机 2 列、iPad 按宽度最多 6 列）。
- 无限滚动：最后 5 个元素出现时预取下一页。
- **返回保持位置**靠「不清空 `items`」实现：详情 / 编辑写回后只按已加载页数做静默刷新，元素 id 基本不变，滚动位置自然保持；只有排序 / 筛选 / 搜索变化才自增 `reloadToken`，由 `ScrollViewReader` 回到顶部。Flutter 版因为刷新时清空列表，两次修复才稳住这个行为。
- **不要用 `.scrollPosition(id:)` 跟踪列表位置**：它在拖动 / 回弹期间每帧回写 `@State`，会让整页 body（含 toolbar 与全部卡片）跟着重算，表现成列表手势发涩。回到顶部用「静态锚点 + `ScrollViewReader.scrollTo`」。
- 下拉刷新：`.refreshable` → `SceneListModel.pullToRefresh()`，只重取首屏并原地替换（保留后续已加载页、不动 `reloadToken`），失败保留旧列表只弹提示；`reload()` 仍只服务排序 / 筛选 / 搜索。
- 刷新互斥：`reload` / `loadMore` / `isRefreshing` 三者互斥，并用代次号丢弃「重载前发出、重载后才回来」的旧分页结果。
- 图片：请求带鉴权头，ImageIO 降采样到卡片实际像素，内存 LRU 上限 200 MB + `URLCache`。
- 资料库四个子页复用同一套 `EntityListModel<Item>`（分页 / 排序 / 搜索 / 保位），详情页的相关短片由 `EntityScenesModel` 单独分页，避免把详情页整页重载。
- 搜索：标题 / 路径 / 详情 + 演员 + 标签 + 工作室四路并行（`async let`），合并去重后按需补齐；结果按「档案 + 关键词 + 排序 + 方向 + 筛选」缓存 60 秒，任何写操作使其失效——**这是 Flutter v1.7.0 的性能核心，不要退化成串行**。
- 精确总数：`count` 用「只查 id」的全量请求算并集，不能把四路 count 相加（会虚高，分页页码错乱）。

## 7. 安全

| 机制 | 原生做法 |
|---|---|
| 安全模式打码 | 单层模糊（不要叠在清晰原图上，Flutter 版曾因两层叠加导致边缘漏内容），长按临时解除 |
| 后台快照遮挡 | `scenePhase == .inactive` 时立即盖上遮罩，验证通过才撤；不能等 `.background` |
| 生物锁 | `LocalAuthentication`，面容优先、指纹回退；不可用时给「重新检测 / 关闭保护并进入」两个出口，不允许永久锁死 |
| 解锁状态 | 进程内有效，冷启动或手动锁定时失效；`manualLock` 与自动锁分开记录 |
| 错误展示 | release 下不渲染异常原文，只显示本地化摘要 + 错误码 |

## 8. 导航与状态

实际实现按「功能各自持有 `NavigationStack` + 本功能的强类型路由枚举」落地，不再引入全局 `Router`：

```swift
// Features/SceneList/SceneListView.swift
enum SceneRoute: Hashable {
    case detail(String)
    case edit(String)
}

// Features/Library/LibraryView.swift
enum LibraryRoute: Hashable {
    case scene(String), tag(String), performer(String), studio(String), group(String)
    case performerCreate, performerEdit(String), performerMerge(id: String, name: String)
    case studioCreate, studioEdit(String)
    case groupCreate, groupEdit(Group)
}
```

- `NavigationStack(path:)` + 强类型路由，替代 Flutter 里的 `Navigator.push`；每个顶层标签各自持有栈，切换标签不丢栈、不丢滚动位置。
- 资料库四个子页共用一个栈：分段控件在栈根部，进入详情后路由接管；子页模型由 `LibraryView` 持有，切页签不重拉数据。
- 多选批量：用 `Set<String>` 的 `SelectionState`，与列表滚动解耦（Flutter 版这里是状态耦合最重的地方）。
- 页面级状态一律 `@Observable` class，用 `@State` 持有，不搞全局单例（`AppSettings` 除外，它需要被锁屏、主题、语言同时观察）。
- **不设全局 Router**：会话（`AppSession`）按档案重建，路由状态必须随会话一起销毁，集中式 Router 反而容易把旧档案的页面栈带过来（Flutter 版换服务器后搜索缓存串库是同类问题）。

## 9. 本地化

- 文案用中文原文作键，两份形态同源：`Resources/Localizable.xcstrings`（sourceLanguage `zh-Hans`，`en` / `ja` 全量，758 条）与 `Core/Support/L10n` 的运行期查表。页面与模型都走 `L10n.t`：视图传 `settings.language`，模型用 `L10n.current`（由 `SettingsStore` 注入）；插值文案用 `L10n.t(template, language, args)` 替换 `{key}`。未收录的键一律回落中文，不会出现空文本。
- 默认语言：偏好初值是 `system`，按**设备偏好语言列表**（`Locale.preferredLanguages.first`）解析，不用 `Locale.current`——后者是 iOS 按包内 lproj 解析出的「App 语言」，包内缺 zh-Hans 时中文设备会被解析成 `en`（v0.1.0 整界面英文即此因）。`zh*`（含 `zh-Hant`）→ 中文、`ja*` → 日文、其余回落英文，与 Flutter 的 `effectiveCode` 一致。`project.yml` 显式声明 `CFBundleLocalizations = [zh-Hans, en, ja]` 与 `CFBundleDevelopmentRegion = en`；界面 `Locale` 由 `effectiveCode` 推出（`L10n.systemLocale`），避免「文案中文 + 系统控件英文」的混排。
- 启动性能可观测：`LaunchMetrics` 在装配时记起点，`RootView.onAppear` 记首帧、列表首次成功加载记首屏；`GraphQLTransport` 与图片解码各自打 signpost（subsystem `com.gtx2090ti.stashgo.native`，category `network` / `image` / `launch`），Instruments 里直接过滤。
- 复数与日期用 `FormatStyle`，不要手写 `"N 岁"` 的拼接：`age.formatted(.number)` + 本地化模板。
- 语言切换后根视图重建（`id(Locale)`），与 Flutter 版 `ValueKey('root-...')` 的做法等价。

## 10. 设计语言

- 优先系统控件与材质：列表、表单、`.searchable`、`.refreshable`、`NavigationStack` 工具栏、`ContentUnavailableView`。
- iOS 26 的 Liquid Glass 材质用作工具栏与浮层背景，**不要**自绘卡片阴影去模仿 Material 的 `Card`（Flutter 版是 `CardThemeData` + `RoundedRectangleBorder`，那套视觉在 iOS 上不成立）。
- 触觉反馈：收藏、批量完成、锁定失败用 `UIImpactFeedbackGenerator` / `UINotificationFeedbackGenerator`。

## 11. 测试

- `Domain`：纯解码测试，用固定 JSON（从 Flutter 版测试里取样本）。
- `Data`：用 `URLProtocol` 桩拦截请求，验证字段裁剪、错误映射、换槽条件、分块与中止条件。
- `Core`：Keychain 用内存替身；文件存储测原子写与损坏恢复。
- 不用 UI 测试兜底核心逻辑——Flutter 版 39 个页面里没有 widget test 也活得好好的，但数据层的回归必须挡住。

## 12. 要复用的教训（来自 Flutter 版 CHANGELOG）

| 曾经的坑 | 原生设计对策 |
|---|---|
| 工作室名搜索 422：0.31 的 `SceneFilterType` 没有 `studio_id`，正确是 `studios` + `INCLUDES` | 筛选键集中在 `SceneFilter.toJSON()`；`studios` 是否可用由 introspection 探测后决定，不散落硬编码 |
| 合并搜索 `count` 虚高导致页码错乱 | count 走「只查 id」全量并集；任一路失败则退回已合并条数，**绝不把各路 count 相加** |
| 冷启动后网络超时设置丢失 | 设置在 `App.init` 里同步载入，再建任何 `URLSession` |
| 后台快照漏内容 | `scenePhase` 的 `.inactive` 阶段就遮挡 |
| 锁屏 fail-open（路由未就绪时提前置位） | 锁状态只由「已解锁」单调推进，路由就绪前不判定通过 |
| 设置页每次 rebuild 重发 introspection | introspection 结果按 `StashAPI` 实例缓存，换档案 / 改地址即随会话重建 |
| 换服务器后搜索缓存串库 | 搜索缓存与筛选选项缓存都按 `AppSession` 隔离，会话以整个档案为 id 重建 |
| 削刮写回把已有标签冲掉（服务端 `tag_ids` 全量替换） | 写回前客户端做并集，单测覆盖 |
| 名字冲突导致整次写回失败 | 冲突只跳过该字段，其余照常提交 |

## 13. 风险与未知

- **无法在本机编译**：我这边是 Linux，没有 Xcode 26 / iOS SDK。所有代码交付都需你在 Mac 上 `xcodegen generate && xcodebuild` 验证；我会把工程定义写成可审的 `project.yml`，减少「打不开工程」这类问题。
- **iOS 26 API 细节**：Liquid Glass 相关 API 的最终签名以你本机 SDK 为准，文档里只写方向，不写死调用。
- **Stash 版本差异**：0.31.0 / 0.31.1 / 未来 0.32 的字段差异靠 introspection 兜，但**降级路径必须在有旧版本服务器时实测**，我这里造不出环境。
- **性能未知**：图片缓存与无限滚动的实际表现要真机 profile，设计目标（首屏 200 条不掉帧）需在 M2 用 Instruments 验证。M7 已把冷启动拆成「首帧 / 首屏」两段并在诊断页展示，剖面时按上面的 signpost 过滤。

## 14. project.yml 草案

```yaml
name: StashGo
options:
  bundleIdPrefix: com.gtx2090ti
  deploymentTarget:
    iOS: "26.0"
  createIntermediateGroups: true
settings:
  base:
    SWIFT_VERSION: "6.0"
    SWIFT_STRICT_CONCURRENCY: complete
    DEVELOPMENT_TEAM: ""          # 本机填自己的 Team
targets:
  StashGo:
    type: application
    platform: iOS
    sources:
      - path: App
      - path: Core
      - path: Domain
      - path: Data
      - path: Features
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.gtx2090ti.stashgo.native
        INFOPLIST_KEY_CFBundleDisplayName: StashGo
        ENABLE_USER_SCRIPT_SANDBOXING: YES
    info:
      path: App/Info.plist
      properties:
        UILaunchScreen: {}
        NSLocalNetworkUsageDescription: 需要访问局域网内的 Stash 服务器
        NSFaceIDUsageDescription: 用于解锁已保存的服务器档案
        NSAppTransportSecurity:
          NSAllowsArbitraryLoads: true    # 内网 HTTP 与自签名 HTTPS
  StashGoTests:
    type: bundle.unit-test
    platform: iOS
    sources: [Tests]
    dependencies:
      - target: StashGo
```

下一步按 [FEATURE_MAP.md](FEATURE_MAP.md) 的 P0 顺序落代码，M1 结束前不碰 UI 细节。
