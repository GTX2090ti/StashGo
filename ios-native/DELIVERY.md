# StashGo iOS 原生版 交付说明与验收清单

核对日期：2026-12-16
核对基准：本仓库当前工作树（HEAD `22f909b`，20 个 Swift 文件 / 1,661 行）
核对方法：逐文件阅读 + `grep` 逐条验证 + 与 `lib/`（Flutter 1.7.2+704 / 21,059 行）对照

---

## 0. 先读这一段：与任务书前提的核对结论

任务书描述的是「M1–M8 已落地、仅 M2 起未编译」。按仓库实际内容核对后，**这个前提不成立**，本文按实际状态写：

| 任务书前提 | 仓库实际 |
|---|---|
| M1–M8 已按 FEATURE_MAP 落地 | **只有 M1**。README 的里程碑表只定义到 M7（[README.md](README.md#L65-L72)），仓库里没有 M8 这一号 |
| M2 起的代码从未编译、从未跑测试 | **全体代码（含 M1）都未编译、未跑测试**。本机无 `xcodegen` / `xcodebuild` / `swift`，只做过 tree-sitter 语法解析 |
| 6 路并发、8 个 REST 辅助、全局 Router 等规格漂移已修正 | **四处漂移全部仍在文档中，一处未改**（见第 3 节） |
| `OSSignposter` 静态实例、catalog 随 `.environment(\.locale)` 切换需重点验收 | 仓库中**没有** `OSSignposter`，**没有** String Catalog，**没有**语言设置与 locale 注入（见 5.4） |

规模核对：

| 维度 | FEATURE_MAP 目标 | 仓库实际 |
|---|---|---|
| GraphQL 操作 | 40（23 查询 + 17 变更） | **0 / 40**；另有表外的 `version()` 1 个 |
| 领域模型 | 17 个 struct | **0 / 17**（只有 `ServerProfile` + `AddrSlot` / `Appearance` 两个枚举） |
| 页面模块 | 39 条模块对照 | **1 条基本落地 + 2 条部分落地**（`login_page` / `settings_page` / `main.dart` 根视图），另有 1 个 FEATURE_MAP 未列的诊断占位页 |
| 文案本地化 | `Localizable.xcstrings`，695 条 × 3 语言 | **无资源文件**，界面文案硬编码中文 |
| 测试 | 数据层回归必须挡住 | 21 个用例，全在 Core/Domain；无 `StashAPI` 选路测试 |

### 状态口径（全文统一）

| 标注 | 含义 |
|---|---|
| **已实现（未编译）** | 代码在仓库中，但从未经过 Swift 编译器、Xcode 构建或测试运行。**不等于可用** |
| **部分实现（未编译）** | 有代码，但只覆盖该验收条的一部分，或存在已知行为缺口（下文逐条注明） |
| **未实现** | 仓库中无对应代码，验收时不可能通过 |

> 「已实现（未编译）」只说明「源码写完了」，不说明「能编译」「能跑」。在 Mac 上 `xcodebuild test` 通过之前，M1 的所有条目都应视为未验证。

---

## 1. 实现范围（仓库实际内容）

### 1.1 数据层

| 文件 | 行数 | 实际职责 | 状态 |
|---|---|---|---|
| `Core/GraphQL/GraphQLTransport.swift` | 131 | 单次 POST：`ApiKey` 请求头、10s 超时、HTTP 状态 → `StashError`、GraphQL `errors[]` 提取、解码失败摘要 | 已实现（未编译） |
| `Core/GraphQL/StashError.swift` | 40 | 6 类可展示错误：`invalidURL` / `transport` / `http` / `graphQL` / `empty` / `decoding`；401/403 单列 `isUnauthorized` | 已实现（未编译） |
| `Core/GraphQL/JSONValue.swift` | 39 | 变量用的最小 JSON 枚举，`Sendable` + 字面量构造 | 已实现（未编译） |
| `Data/StashAPI.swift` | 147 | `actor`；`version()` + 私有 `query()` 骨架；每档案内网/外网双槽；失败换槽重试一次，20s 冷却；mutation 不重试；401 不换槽 | 部分实现（未编译） |
| `Core/Network/NetLog.swift` | 57 | `actor`，环形缓冲 200 条，只记方法/URL/状态/耗时/错误摘要 | 已实现（未编译） |
| `Core/Storage/KeychainStore.swift` | 67 | `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`；`SecItemUpdate` 优先，缺条目再 `SecItemAdd` | 已实现（未编译） |
| `Core/Storage/SettingsStore.swift` | 196 | `@MainActor @Observable`；档案 JSON 原子写、坏档改名、偏好 `UserDefaults`、超时同步载入 | 已实现（未编译） |
| `Core/Support/URLNormalizer.swift` | 30 | 补 `http://`、去尾斜杠、保留路径前缀、拼 `/graphql`、展示用主机 | 已实现（未编译） |
| `Domain/ServerProfile.swift` | 75 | 档案（UUID / 名称 / lanURL / wanURL）、`AddrSlot`、`Appearance` | 已实现（未编译） |

行为要点（与 Flutter 对照后的实际语义，验收时按这些判断）：

- **鉴权**：`ApiKey` 走请求头，与 Flutter `_headers` 一致，不用 `Authorization`。
- **超时**：`AppContainer.session` 在设置载入之后构造，超时改变即重建会话（`App/AppContainer.swift:23-37`）。冷启动回默认值的老问题在设计上已规避。
- **选路**：只有一次换槽机会，且换槽后 20 秒内不再换（`Data/StashAPI.swift:132-139`）。**没有**独立 `NetRouter`，**没有** NWPathMonitor，**没有**双地址延迟探测。
- **换槽条件偏宽**：除 mutation 与 401/403 外，`graphQL` 错误与 `decoding` 失败同样会触发换槽（`Data/StashAPI.swift:128-139`）。Flutter 侧只对链路层错误（`SocketException` / `TimeoutException` / `HandshakeException` / `ClientException`）自愈，业务错误不换地址。这是当前实现与 Flutter 的实质差异，会掩盖真实报错。
- **写回语义**：尚无任何 mutation，无法评价「只提交差异字段」。

### 1.2 页面与交互

| 模块 | 文件 | 实际内容 | 状态 |
|---|---|---|---|
| 登录 | `Features/Login/LoginView.swift` + `LoginModel.swift` | 档案名、内网/外网地址、API Key、连接按钮；成功显示 `已连接 · Stash x.y.z`；401/403 给中文提示 | 已实现（未编译） |
| 主界面 | `Features/Home/HomeView.swift` | **诊断占位页**：档案、当前槽位、往返延迟、连续失败、上次选路、重新检测、设置 sheet；页内自述「短片列表在 M2 接入」 | 部分实现（未编译） |
| 设置 | `Features/Settings/SettingsView.swift` | 外观三档、安全模式/生物锁开关（仅持久化）、两个超时 Stepper、档案列表（切换/左滑删除）、存储降级提示、关于 | 部分实现（未编译） |
| 根路由 | `App/StashGoApp.swift` | 有档案 → `HomeView`，否则 `LoginView`；无 `Router` / `Route` / `NavigationStack(path:)` | 已实现（未编译） |
| 依赖装配 | `App/AppContainer.swift` | `SettingsStore` + `NetLog` + 按超时缓存的 `URLSession` + `StashAPI` 工厂 + 登录探测 | 已实现（未编译） |

页面缺口（对照 FEATURE_MAP 第三节）：短片列表/详情/编辑/筛选、演员、工作室、标签、集合、收藏、资料库、刮削、识别、合并、去重、统计、任务、插件、刮削器包、诊断页、网络日志页、Releases、锁屏——**全部未实现**。主界面目前只能看连接状态。

**多档案的 UI 缺口**：`SettingsView` 只有「切换 / 删除」，没有「新增档案」入口（`Features/Settings/SettingsView.swift:63-94`）。要建第二个档案，必须先把现有档案全部左滑删除，让根视图退回登录页。`SettingsStore` 的存储层支持多档案，缺的是入口。

### 1.3 测试清单（5 个文件 / 21 个用例）

| 文件 | 用例数 | 覆盖点 |
|---|---|---|
| `Tests/GraphQLTransportTests.swift` | 4 | 200+data 正常解码、`ApiKey` 请求头、POST 方法；401 → `.http` + `isUnauthorized`；200+`errors[]` → `.graphQL` 并保留服务端原话；`data: null` → `.empty` |
| `Tests/SettingsStoreTests.swift` | 5 | 档案落盘并重启可读；偏好持久化；删除当前档案回退到剩下那个；坏档改名不崩；同一 UUID 重复保存是更新不是新增 |
| `Tests/URLNormalizerTests.swift` | 8 | 补协议/去斜杠；https 与大小写协议不改写；空输入不造 `http://`；路径前缀保留；展示用主机去路径；`ServerProfile` 首选槽位、双槽端点、Keychain account 可复现 |
| `Tests/JSONValueTests.swift` | 3 | 标量裸值编码；嵌套对象/数组结构；字面量构造变量表 |
| `Tests/KeychainStoreTests.swift` | 1 | 写/读/覆盖/删除往返 |

未覆盖（按 ARCHITECTURE 第 11 节的标准算缺口）：

- `StashAPI` 的选路、换槽、冷却、mutation 不重试——**零测试**，而这层正是 Flutter 历史 bug 集中区。
- `AppContainer` 的会话重建与超时生效——零测试。
- 任何领域模型解码（`Scene` / `Performer` / …）——模型本身不存在。
- UI 测试——按设计不做，可接受。

---

## 2. 与 Flutter 版的有意差异

### 2.1 代码里已经成立、可核对的差异

| 项 | Flutter 版 | 原生版 | 评价 |
|---|---|---|---|
| 密钥存储 | `flutter_secure_storage` 插件 | 系统 Keychain 直连，`AfterFirstUnlockThisDeviceOnly` | 对齐语义，去掉桥接层 |
| 失败降级 | 写入失败降级保存并标记 | `SettingsStore.saveProfile` 捕获 Keychain 失败置 `storageAvailable = false`，不阻塞登录 | 已实现（未编译）；**读取失败不置位**，只覆盖写入路径 |
| 错误展示 | 原始异常文本可能外泄 | 6 类枚举 + `errorDescription`，UI 只读枚举 | 已实现（未编译） |
| 选路触发 | `NetHealth`：阈值 2 次、20s 冷却、只认链路层错误 | `StashAPI` 内嵌：**1 次失败即换**、20s 冷却、**不区分错误类型** | 有意简化，但条件过宽，见 1.1 |
| 连接池自愈 | `ApiSession.reset()` 重建 client，丢弃死连接 | 无对应能力；只有超时变更时重建会话 | 缺失 |
| 登录前置 | 可直接进主界面再报错 | 先探测 `version()` 成功才落盘档案，避免存进连不上的配置 | 有意差异，体验更好 |
| 粘贴菜单 | `zh_toolbar.dart` 自绘（鸿蒙遗留） | 不迁移，用系统文本菜单 | 已在 FEATURE_MAP 第五节登记 |
| 视觉体系 | Material `Card` / `Chip` / 自绘阴影 | 系统控件 + `Form` / `List` / `LabeledContent`，无自绘材质 | 有意差异 |

### 2.2 任务书点名的五项：只有设计意图，没有代码

| 项 | 设计意图 | 代码状态 | 落地依赖 |
|---|---|---|---|
| 编辑只提交差异字段 | 记录原始值，只提交改动字段，清空字段显式写空 | **未实现**（无编辑页、无 mutation） | M2 `Features/SceneEdit` + `UpdateScene` |
| 返回静默刷新保位 | 详情返回后静默重拉当前页，恢复滚动位置 | **未实现**（无列表、无 `ScrollPosition` 保存） | M2 `Features/SceneList` |
| 标签服务端分页 | 标签列表走服务端分页，而非一次拉全量 | **未实现**。对照：Flutter `lib/pages/tags_page.dart:41` 调 `allTags()` 全量拉取后**客户端过滤**，无分页 | M3 `Features/Tag/TagList` |
| 集合无删除入口 | 不提供删除集合，避免误删 | **未实现**（无集合页）。对照：Flutter 全仓无 `groupDestroy`/`deleteGroup`，本就没有删除入口 | M3 `Features/Group` |
| NetRouter 只做链路自愈 | 选路只处理链路层失败，业务错误不换地址 | **名称与实现都不符**：无 `NetRouter` 类型；现有换槽在 `StashAPI` 内，且对 `graphQL` / `decoding` 错误也换槽 | 需在 M2 前先修正换槽条件 |

> 说明：「标签服务端分页」相对 Flutter 是**有意差异**（Flutter 是全量+客户端过滤）；「集合无删除入口」相对 Flutter 是**保持一致**，不是差异。两者当前都只是约定。

---

## 3. 规格漂移核对：任务书称已修正，实际全部仍在

逐条给出位置与事实，便于直接改文档。

| # | 漂移项 | 文档位置与原文 | 实际 | 结论 |
|---|---|---|---|---|
| 1 | 6 路并发 | `ARCHITECTURE.md:75`「单个任务内部 **6 路并发**」；`FEATURE_MAP.md:147`「串行队列 + 6 路并发」 | Flutter 实际是 **4 路**：`lib/pages/scene_list_page.dart:332 const concurrency = 4`、`lib/pages/performer_detail_page.dart:367` 同值；`bulkSceneUpdate` 按 **100** 个分块（`scene_list_page.dart:73`）。原生侧 `BatchTaskCenter` **根本没有** | 未修正，且原生无实现可对齐 |
| 2 | 8 个 REST 辅助 | `FEATURE_MAP.md:71`「另有 **8 个**非 GraphQL 的 REST 辅助（…）」 | 括号里列了 **10 个**（`version`、`metadataScan`、`generate`、`generateCovers`、`identifyScenes`、`clean`、`autoTag`、`jobQueue`、`plugins`、`reloadScrapers`）；且这 10 个在 Flutter 里**全部走 GraphQL**：`version` `stash_api.dart:211`、`metadataScan` `:222`、`generate` `:268`、`generateCovers` `:331`、`identifyScenes` `:363`、`clean` `:464`、`autoTag` `:479`、`jobQueue` `:606`、`plugins` `:632`、`reloadScrapers` `:965`。真正的非 GraphQL 请求只有图片下载 `fetchImageAsBase64`（`:2082`，普通 GET） | 未修正。数字错、协议也错 |
| 3 | 全局 Router | `ARCHITECTURE.md:115-125` 给了 `enum Route` + `@Observable final class Router`；同文件 `:130` 又写「不搞全局单例」 | 自相矛盾，且代码里没有 `Router`/`Route`：`App/StashGoApp.swift:21-29` 直接用 `if settings.hasProfile` 切换视图 | 未修正，属未被使用的草案 |
| 4 | GraphQL 客户端形状 | `ARCHITECTURE.md:28-38` `protocol GraphQLClient` + `GraphQLOperation` + `FieldSet` 运行时裁剪 | 实现是 `struct GraphQLTransport` + 泛型 `send`，**没有协议、没有操作类型、没有 introspection 裁剪**。ARCHITECTURE 第 12 节「编译期不允许硬编码筛选键」目前没有任何机制支撑 | 未修正；这是最要紧的一条，会影响后续写回正确性 |
| 5 | String Catalog | `README.md:33`、`ARCHITECTURE.md:134`、`FEATURE_MAP.md:152` 均称使用 `.xcstrings`、3 语言 | 仓库无任何资源文件、无 `.xcstrings`、无 `Resources/`；界面全为硬编码中文字面量；`SettingsStore` 没有语言项，只有 `appearance` | 未修正 |
| 6 | NetRouter / 延迟探测 | `ARCHITECTURE.md:58`「一个 `actor NetRouter`，内部 `slots`，`AsyncStream` 通知 UI」；`FEATURE_MAP.md:143`「`Core/Network/NetRouter`」 | 无该类型、无 `AsyncStream`、无双路探测；选路逻辑内嵌在 `Data/StashAPI.swift:84-146` | 未修正 |
| 7 | Domain 层禁引 SwiftUI | `ARCHITECTURE.md:15` Domain「禁止引用 SwiftUI、URLSession、Keychain」 | `Domain/ServerProfile.swift:2` 直接 `import SwiftUI`，只为 `Appearance.colorScheme` 返回 `ColorScheme?` | 未修正（分层违规，当前不影响编译） |
| 8 | 里程碑编号 | 任务书称 M1–M8 | README 里程碑表只有 **M0–M7**（`README.md:65-72`） | 编号口径需统一 |
| 9 | M1 落地清单含 `App/Info.plist` | `README.md:82` 把 `App/Info.plist` 列入「已落地文件」 | 仓库无该文件，它由 `project.yml` 的 `info.path` 在 `xcodegen generate` 时生成 | 表述需改 |

`README.md:5` 自身写的是「M1 代码已落地…待在 Mac 上首次编译验证」，与仓库一致；漂移集中在 `ARCHITECTURE.md` 与 `FEATURE_MAP.md`。

---

## 4. 明确没做的能力

以下全部**未实现**，验收时不要按已有功能对待：

- **GraphQL**：FEATURE_MAP 的 40 个操作一个都没有（`findScenes`、`scene(id:)`、`updateScene`、`bulkUpdateScenes`、`sceneMerge`、`scrape*`、`findPerformers`…）。只有 `version()`。
- **模型**：`Scene`、`ScenePaths`、`SceneFile`、`Performer`、`Studio`、`Tag`、`Group`、`FindResult`、`SceneFilter`、`Scraper`、`StashBox`、4 个 `Scraped*`、`ScraperPackage`、`PackageSource` 全部不存在。
- **页面**：第 1.2 节列出的 20 余个模块全部没有。
- **批量任务**：`BatchTaskCenter` / 串行队列 / 4 路并发 / 3 次失败中止 / 取消 / 进度，全部没有。
- **网络自愈**：`NetHealth` 阈值判定、`ApiSession` 连接池重建、双地址延迟探测，没有；只有「失败换槽一次」。
- **安全**：安全模式打码、长按临时解除、后台快照遮挡、`LocalAuthentication` 生物锁、手动锁定，全部没有。设置里的两个开关只写 `UserDefaults`，不产生任何行为。
- **图片**：无 `URLCache` 封装、无 LRU 200 MB、无降采样、无 `RemoteImage`，连占位实现都没有。
- **本地化**：无 `.xcstrings`、无语言切换、无 `FormatStyle` 本地化模板。
- **导航**：无 `Route` 枚举、无可序列化导航栈、无多选 `SelectionState`。
- **诊断/日志页**：`NetLog` 有数据，但没有页面能看；`Features/Diagnostics`、`Features/NetLog` 未实现。
- **筛选选项缓存**：`FilterOptionsCache` 未实现（`Data/` 下只有 `StashAPI.swift`）。

---

## 5. 验收清单 A：macOS 编译与测试

### 5.1 前置

- macOS 26 + Xcode 26（需要 iOS 26 SDK 与 iOS 26 模拟器 runtime）
- `brew install xcodegen`
- 真机运行前在 target `StashGo` → Signing & Capabilities 选自己的 Team（`project.yml` 的 `DEVELOPMENT_TEAM` 故意留空）
- Bundle ID：`com.gtx2090ti.stashgo.native`（可与 Flutter 版 `com.gtx2090ti.stashscrubber` 同机共存对照）

### 5.2 命令（按顺序，每步都要留输出）

```bash
cd ios-native

# 1. 生成工程：第一道关，只验证 project.yml 能展开
xcodegen generate
xcodebuild -list -project StashGo.xcodeproj

# 2. 只编译（模拟器，不跑测试）
xcodebuild build \
  -project StashGo.xcodeproj \
  -scheme StashGo \
  -destination 'platform=iOS Simulator,name=iPhone 17'

# 3. 跑测试（Keychain 与 URLProtocol 用例都要求模拟器）
xcodebuild test \
  -project StashGo.xcodeproj \
  -scheme StashGo \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

`xcodebuild -list` 必须能看到 scheme `StashGo` 与 target `StashGoTests`；看不到说明 `project.yml` 的 `schemes` 段没生效，先修工程定义再看编译错误。

### 5.3 已知最可能出问题的点（按暴露顺序）

| # | 位置 | 预期现象 | 风险 | 处理 |
|---|---|---|---|---|
| 1 | `project.yml:4-5` `deploymentTarget iOS 26.0` | `Unable to find a destination matching…` / `iOS 26 SDK not found` | 高（环境类，最先卡） | 装 iOS 26 runtime；或用 `-destination 'generic/platform=iOS'` 先只验证编译 |
| 2 | `App/StashGoApp.swift:5` `@State private var container = AppContainer()` | `call to main actor-isolated initializer 'init(settings:log:)' in a synchronous nonisolated context` | 中 | 存储属性默认值在 nonisolated 上下文求值，而 `AppContainer` 是 `@MainActor`。若报错，把 `AppContainer` 改成在 `StashGoApp.init()` 里构造并给 `init` 标 `@MainActor`，或让属性类型为 `AppContainer` + 延迟到 `.task` 赋值 |
| 3 | `Tests/*` 全部 `@testable import StashGo` | `No such module 'StashGo'` / 链接期 `undefined symbol` | 中 | 测试 target 依赖 App target 需要 test host 与 `ENABLE_TESTABILITY=YES`（Debug 默认开）。`project.yml:54-64` 未显式写 `TEST_HOST`/`BUNDLE_LOADER`，XcodeGen 通常会补；若没补，显式加上 |
| 4 | `Tests/GraphQLTransportTests.swift:33-37` | `capture of non-Sendable … in @Sendable closure` / `main actor-isolated … cannot be referenced` | 中 | `StubURLProtocol.responder` 是 `@Sendable (URLRequest) throws -> (HTTPURLResponse, Data)`，闭包里调用了 `#expect`。若报错，把断言移出闭包：闭包只把 request 存到 `nonisolated(unsafe)` 变量，测试体里再断言 |
| 5 | `Tests/GraphQLTransportTests.swift:106` `nonisolated(unsafe) static var responder` | 编译通过；Swift 6 下为未检查数据竞争 | 中（不稳定） | `.serialized` 只保证用例串行，不保证 `URLProtocol` 回调线程。若偶发失败，把 `responder` 改成 `Mutex`/`OSAllocatedUnfairLock` 保护，或每个用例独立 `protocolClasses` 子类 |
| 6 | `Tests/KeychainStoreTests.swift` + `SettingsStoreTests` 写 Keychain | `OSStatus -34018`（`errSecMissingEntitlement`）导致用例失败 | 中 | 模拟器 + host app 通常可用；CI 无签名会失败。判定为环境问题，不算代码缺陷，但要在报告里区分 |
| 7 | `Tests/GraphQLTransportTests.swift:7` 用 `final class` 做 suite | `class '…' does not conform to Sendable` | 低 | 若报错改成 `struct` + 静态/实例方法 |
| 8 | `Domain/ServerProfile.swift:2` `import SwiftUI` | 当前可编译；若把 Domain 拆成独立 target 立刻失败 | 低（结构性问题） | 把 `Appearance.colorScheme` 移到 Features 层，Domain 只留 rawValue |
| 9 | `App/AppContainer.swift:23-37` | 无编译错误；超时变更后旧 `URLSession` 未 `invalidateAndCancel`，且已创建的 `StashAPI` 仍持有旧 session | 低（逻辑/泄漏） | 内存与行为都要真机观察；改超时后需重新 `api(for:)` 才生效 |
| 10 | `project.yml:11-12` | `SWIFT_STRICT_CONCURRENCY` 与 `SWIFT_VERSION 6.0` 同时存在 | 低 | `SWIFT_VERSION 6.0` 已是 Swift 6 语言模式，前者冗余，不报错 |

### 5.4 任务书点名的三项专项核对

| 点名项 | 仓库实际 | 结论 |
|---|---|---|
| `OSSignposter` 静态实例在 Swift 6 严格并发下的 `Sendable` | `grep -rn "Signpost" ios-native` **无任何结果**；全仓未使用 `os.signpost` / `OSSignposter` | **该风险点不成立**。没有代码可错，也没有性能剖析埋点。若后续补 Signpost，`OSSignposter` 是 `Sendable` 的 struct，`private static let` 即可，不需要 `nonisolated(unsafe)` |
| M1 的 `nonisolated(unsafe)` | 只在 `Tests/GraphQLTransportTests.swift:106`，是测试桩的静态 `responder`；**App 代码里没有** `nonisolated(unsafe)` | 风险在测试，不在 M1 业务代码；见 5.3 第 5 条 |
| catalog 是否随 `.environment(\.locale)` 切换 | 无 `.xcstrings`、无 `Resources/`、无 `Locale` 注入、无语言设置项；`App` 只注入了 `.environment(container)` 与 `.preferredColorScheme` | **当前无法执行该验收**：没有 catalog 可切。要等 M6/M7 补 `Localizable.xcstrings` + `SettingsStore` 语言项 + 根视图 `.environment(\.locale, …)` 与 `id(locale)` 重建后才能测 |

### 5.5 通过标准

- `xcodegen generate` 无错，`xcodebuild -list` 出现两个 target 与 `StashGo` scheme。
- `xcodebuild build` 成功（零 error；warning 逐条记录，M7 才要求清零）。
- `xcodebuild test` 21 个用例全绿，其中 `KeychainStoreTests`、`SettingsStoreTests` 的 Keychain 相关断言不得因环境跳过。
- 任何一条失败，把报错原文与 `xcodebuild` 日志贴回，按 5.3 的顺序定位，不要先改业务逻辑。

---

## 6. 验收清单 B：真机逐项

### 6.0 标注说明

任务书要求所有条目标「已实现（未编译）」。但 M2 起在仓库里没有任何代码，若照此标注会与事实相反，因此：**M1 行用「已实现（未编译）/ 部分实现（未编译）」，M2–M7 行一律「未实现」**。这是全文唯一偏离任务书措辞之处，依据是任务书同时要求「如实标注，不要把代码完成写成可用」。

优先级沿用 FEATURE_MAP：P0 阻断主链路，P1 功能对齐，P2 打磨。

### 6.1 M0 / M1：工程骨架、数据层、登录与档案

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M1-1 | `xcodegen generate` 后工程能在 Xcode 26 打开并编译 | 无错 | P0 | 部分实现（未编译）——工程定义已写，从未生成 |
| M1-2 | 输入内网地址 + API Key，点「连接」 | 显示 `已连接 · Stash <版本>`，延迟有值 | P0 | 已实现（未编译） |
| M1-3 | 输入错误 API Key | 显示「API Key 无效（401/403）…」而非英文原文 | P0 | 已实现（未编译）；仅当服务端返回 HTTP 401/403 才命中，若鉴权失败以 200 + GraphQL error 返回，会退化成英文原话，需实测确认 |
| M1-4 | 杀掉 App 重开 | 仍是已登录状态，档案名与地址都在 | P0 | 已实现（未编译）——`profiles.json` + Keychain |
| M1-5 | 内网/外网都填，关闭 Wi-Fi 后操作 | 自动改走外网并在诊断区显示当前槽位 | P0 | 部分实现（未编译）——无 NWPathMonitor，不会「断开即切」；只在**下一次请求失败后**换槽。且 GraphQL/解码错误也会触发换槽（见 1.1） |
| M1-6 | 外网地址填错、内网正常 | 首次失败即切回内网，20s 内不来回横跳 | P0 | 已实现（未编译） |
| M1-7 | 主界面显示版本、当前地址、往返延迟、连续失败 | 数字真实，不是占位 | P1 | 部分实现（未编译）——延迟是整次 GraphQL 往返回包耗时；每次刷新成功都会把「上次选路」改写成「<槽位> 直连」，登录时记录的原因会被覆盖 |
| M1-8 | 设置里把请求/整体超时改为 12s / 40s，杀进程重开 | 仍是 12/40，不回默认 10/15 | P0 | 已实现（未编译） |
| M1-9 | 设置里切换到另一个档案 | 主界面标题与地址随之变化 | P0 | 已实现（未编译） |
| M1-10 | 设置里新增第二个档案 | 能新增并保留两个档案 | P1 | 未实现——设置页没有新增入口，只能删光档案退回登录页 |
| M1-11 | 左滑删除档案 | 档案消失，对应 Keychain 条目一并清除 | P1 | 已实现（未编译）——Keychain 清理无法从 UI 直接观测，需用「删掉后重新添加同 UUID」或调试器确认 |
| M1-12 | 模拟 Keychain 写入失败（如无锁屏密码的设备策略） | 设置页出现「本地存储不可用」，仍可登录 | P1 | 部分实现（未编译）——只在写入失败置位；`apiKey(for:)` 读取失败静默返回空串，不置 `storageAvailable` |
| M1-13 | 手工把容器内 `profiles.json` 改坏后启动 | 不崩溃，坏档改名 `profiles.corrupt.json`，从空列表开始 | P2 | 已实现（未编译） |
| M1-14 | 外观三档切换 | 立即生效，重启保持 | P2 | 已实现（未编译） |
| M1-15 | 「安全模式」「生物识别锁」开关 | 开关可切换、重启保持 | P2 | 部分实现（未编译）——**只持久化，无打码、无 LocalAuthentication**，不具备任何安全效果 |
| M1-16 | 设置页「Flutter 版对照」版本号 | 与 `pubspec.yaml` 的 `1.7.2+704` 一致 | P2 | 已实现（未编译） |

### 6.2 M2：短片主链路（FEATURE_MAP P0 全部）

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M2-1 | 双排横版卡片列表，首屏 60 条封面 | 不掉帧 | P0 | 未实现 |
| M2-2 | 滚动到底自动加载下一页 | 分页总数与 Flutter 版一致（`count` 走只查 id 并集，不虚高） | P0 | 未实现 |
| M2-3 | 进详情再返回 | 列表保持原滚动位置，静默刷新不闪白 | P0 | 未实现 |
| M2-4 | 筛选面板多选后列表即时刷新、可清空 | 条件与 Flutter 版一致（工作室用 `studios` + `INCLUDES`，不是 `studio_id`） | P0 | 未实现 |
| M2-5 | 详情页封面不裁切、文件区可复制路径、多文件可设默认 | 路径复制到剪贴板内容正确 | P0 | 未实现 |
| M2-6 | 编辑只提交改动字段；清空某字段后服务端真的变空 | 与 Web UI 复核一致 | P0 | 未实现 |
| M2-7 | 多选批量收藏/评分/标签 | 每 100 个分块（`bulkSceneUpdate`），4 路并发，与 Web UI 一致 | P0 | 未实现 |

### 6.3 M3：演员 / 工作室 / 标签 / 集合 / 收藏 / 统计

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M3-1 | 演员、工作室、标签列表与详情折叠分组 | 六组字段与 Flutter 版一致 | P1 | 未实现 |
| M3-2 | 标签列表分页 | 服务端分页；对照 Flutter 目前是全量 + 客户端过滤 | P1 | 未实现 |
| M3-3 | 演员合并 | 源演员相关短片/标签归并到目标 | P1 | 未实现 |
| M3-4 | 收藏页三子页、资料库四子页 | 与 Flutter 版同屏一致 | P1 | 未实现 |
| M3-5 | 集合列表/详情/新建 | 无删除入口（与 Flutter 一致） | P1 | 未实现 |
| M3-6 | 统计页 | 指标与 Flutter 版一致（新版 `group_count`、旧版回退 `movie_count`） | P1 | 未实现 |

### 6.4 M4：刮削、批量识别、合并、去重

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M4-1 | 三模式刮削（片段 / 名称 / URL）+ Stash-box | 预览字段齐全 | P1 | 未实现 |
| M4-2 | 写回不覆盖已有标签/工作室 | 客户端做并集，`tag_ids` 不全量替换 | P1 | 未实现 |
| M4-3 | 名字冲突时只跳过该字段 | 其余字段照常提交，不整次失败 | P1 | 未实现 |
| M4-4 | 批量识别（源 + 文件夹多选） | 任务进度可见 | P1 | 未实现 |
| M4-5 | 短片合并、去重（phash 距离）+ 多选合并 | 与 Flutter 版结果一致 | P1 | 未实现 |

### 6.5 M5：任务、扫描、插件、刮削器包

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M5-1 | 扫描 / 生成封面 / 全量生成 | 进度实时刷新，可取消 | P2 | 未实现 |
| M5-2 | 任务队列页 | 串行执行，离开页面仍继续 | P2 | 未实现 |
| M5-3 | 插件列表、启停、任务数 | 与 Stash Web UI 一致 | P2 | 未实现 |
| M5-4 | 刮削器包安装/搜索 | 安装后自动重载刮削器列表 | P2 | 未实现 |

### 6.6 M6：安全与外观

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M6-1 | 安全模式打码 | 单层模糊，长按临时解除，边缘不漏内容 | P1 | 未实现 |
| M6-2 | 切到多任务界面 | 看不到缩略图内容（`.inactive` 即遮挡） | P1 | 未实现 |
| M6-3 | 生物锁 | 面容优先、指纹回退；不可用时有两条出口，不永久锁死 | P1 | 未实现 |
| M6-4 | 手动锁定 | 冷启动与手动锁定都失效解锁态 | P1 | 未实现 |
| M6-5 | 三语切换即时生效 | 切语言后根视图重建，文案即时变 | P2 | 未实现（且无 catalog，见 5.4） |
| M6-6 | 诊断页 / 网络日志页 | 选路原因、延迟、脱敏请求日志可见 | P2 | 未实现（`NetLog` 有数据，无页面） |

### 6.7 M7：打磨

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M7-1 | String Catalog 全量（695 条 × 3） | 无硬编码文案 | P2 | 未实现 |
| M7-2 | 无障碍标签 | VoiceOver 可读出所有操作 | P2 | 未实现 |
| M7-3 | 冷启动到列表首屏（内网） | ≤ 1.5s | P2 | 未实现（无列表可测） |
| M7-4 | 编译无警告、数据层测试补全 | 含 `StashAPI` 选路、mutation 不重试、分块并发上限 | P2 | 未实现 |

---

## 7. 状态汇总与建议下一步

**一句话**：仓库是一个**只完成 M1、从未编译**的原生骨架——数据层与登录/档案链路写得比较完整，页面只有登录、诊断占位主界面和设置 sheet；FEATURE_MAP 的 40 个操作、17 个模型、39 条页面模块基本为空。

建议顺序（每步都以可验证产物结束）：

1. **先让它编译**：Mac 上跑 5.2 的命令，按 5.3 的表逐条消错。编译没通过前不写新页面。
2. **修换槽条件**：把 `Data/StashAPI.swift:128-139` 的换槽限制在链路层错误（对齐 Flutter `isConnectivity`），并补 3 个用例：链路失败换槽、GraphQL 错误不换槽、mutation 不重试。这是 M2 之前最划算的一笔。
3. **补文档漂移**：第 3 节 9 条逐条改 `ARCHITECTURE.md` / `FEATURE_MAP.md` / `README.md`，尤其是「6 路 → 4 路 + 100 分块」「8 个 REST → 10 个 GraphQL 任务操作 + 1 个图片 GET」「删掉或标注 Router 草案」「String Catalog 标注为未落地」。
4. **再落 M2 主链路**：`FindScenes` → `FindScene` → `UpdateScene` → `BulkSceneUpdate`，然后列表/详情/编辑三个页面。写回语义先对照 Flutter `scene_edit_page.dart:252-287`（它只提交非空字段，清空字段不会写回），原生要在这一步就用「差异提交 + 显式清空」把它修掉，并在 FEATURE_MAP 的 P0 清单里勾掉「清空某字段后服务端真的变空」。
5. **补语言与资源**：`Localizable.xcstrings` + `SettingsStore` 语言项 + 根视图 `id(locale)`，否则 M6-5、M7-1 无法验收。

未验证部分的统一表述建议：**「已实现（未编译）—— 源码完成，未在 Xcode 下构建，未跑测试，未上真机」**。不要把「代码完成」写成「可用」，也不要把 M1 的完成度外推到 M2–M7。
