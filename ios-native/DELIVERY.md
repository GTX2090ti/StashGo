# StashGo iOS 原生版 交付说明与验收清单

- 核对基准：`origin/main` @ `f2f3043`（本工作区分支 `delivery/main-f2f3043`，与 `origin/main` 同一提交）
- 规模：**116 个 Swift 文件 / 21,612 行**；19 个测试文件 / **143 个 `@Test` / 23 个 suite**；String Catalog 758 条 × 3 语言
- 编译状态：**已编译，143 个 `@Test` 全绿（Codemagic #10，Xcode 27.2 / iOS 26 模拟器）**。构建号 #10 在 `f2f3043` 上 9 步全部 success，产出 `StashGo.app`，`ios-native/build/TestResults.xcresult` 随 artifact 发布；本机仍无 macOS / Xcode，文档改动只做静态编辑
- 结论：M1–M8 的代码范围基本齐全；上一版列出的 9 条规格漂移 **8 条已修正、1 条仍在（Domain 引 SwiftUI）**；「换槽条件过宽」**已修正**

---

## 0. 结论摘要

| 项 | 本轮核对结果 |
|---|---|
| 交付范围 | M1–M8 的主干功能均已落地：数据层、短片主链路、资料库、刮削/去重、任务/插件/包、安全/语言/日志、文案/性能、识别/统计/自愈 |
| 可交付状态 | 以「已实现（已编译）」为主，少数条目标「部分实现」；**编译与单元测试已验证**（Codemagic #10，143/143），但 **39 个页面仍无 UI 测试、无真机验证** |
| 9 条旧漂移 | 已修正 8 条（6 路并发、8 个 REST 辅助、全局 Router、GraphQL 客户端形状、String Catalog、NetRouter、M8 编号、Info.plist 清单）；仍在 1 条（Domain 引 SwiftUI） |
| StashAPI 换槽 | **缺陷已修正**：只有 `.transport` 或 HTTP ≥ 500 才换槽，mutation 永不重试（`Core/GraphQL/StashError.swift:52-61`、`Data/StashAPI.swift:226-232`） |
| 未做 | 收藏的演员/工作室子页、Releases 页、设置里的「新增档案」入口、文档声称的「手动锁定地址」 |
| 新增漂移 | 6 条（手动锁定地址无实现、错误枚举名过期、project.yml 草案过期、操作计数口径、代码量估算、原子写描述），见 3.2 |

### 状态口径

| 标注 | 含义 |
|---|---|
| **已实现（已编译）** | 代码在 `f2f3043` 上通过 Codemagic #10 编译；143 个 `@Test` / 23 个 suite 全绿（Xcode 27.2 / iOS 26 模拟器）。**不代表 UI 与真机可用** |
| **部分实现（已编译）** | 有代码且通过编译 / 测试，但只覆盖验收条的一部分，或存在已知缺口 |
| **未实现** | 仓库中无对应代码 |
| **待实测** | 代码存在，但验收目标是性能 / 视觉 / 交互指标，必须真机测 |

> 「已实现（已编译）」只说明**源码编译通过、单元测试通过**，不说明页面在真机上可用。UI 层没有测试兜底，39 个页面必须按第 7 节逐项上真机。

---

## 1. 交付范围（按仓库实际内容）

### 1.1 规模

| 目录 | 文件数 | 行数 | 内容 |
|---|---|---|---|
| `App/` | 3 | 247 | 入口、根视图/锁屏拦截、依赖装配、档案会话 |
| `Core/` | 16 | 2,808 | GraphQL 传输与错误、NetHealth、NetLog、Keychain、设置、语言、L10n、图片、格式化、性能打点 |
| `Data/` | 17 | 3,241 | `StashAPI` 主干 + 12 个按领域拆分的扩展、搜索、筛选缓存、批量任务、批量写 |
| `Domain/` | 11 | 2,203 | 37 个 struct + 8 个 enum（Scene / Performer / Studio / Tag / Group / Scrape / Package / Task / Stats / Draft） |
| `Features/` | 50 | 10,151 | 18 个目录（17 个页面域 + `Shared`） |
| `Tests/` | 19 | 2,962 | 143 个 `@Test` |
| `Resources/` | 1 | — | `Localizable.xcstrings`，758 条，`zh-Hans` 原文 + `en` / `ja` 全量翻译 |

对照 Flutter 版：21,059 行 Dart → 21,612 行 Swift，行数已对齐。

### 1.2 数据层

| 文件 | 职责 |
|---|---|
| `Data/StashAPI.swift` | `actor`：槽位、换槽冷却、健康度回调、introspection 缓存、唯一请求出口 `request(_:variables:timeout:)` |
| `Data/StashAPI+Scenes.swift` | `findScenes`（两种重载）、`scene(id:)`、`sceneIDs`、`updateScene`、`bulkUpdateScenes`、`addPlay`、`resetPlays` |
| `Data/StashAPI+Library.swift` | 筛选选项、演员/标签/工作室/集合分页、`sceneGroups`、创建标签/工作室/集合 |
| `Data/StashAPI+Performers.swift` | 演员详情、更新、创建、删除、合并 |
| `Data/StashAPI+Studios.swift` | 工作室详情、更新、删除 |
| `Data/StashAPI+Tags.swift` | 标签详情、`findTagsPaged`（服务端分页 + `q`） |
| `Data/StashAPI+Groups.swift` | 集合详情、更新（只增删成员，无删除集合） |
| `Data/StashAPI+Duplicates.swift` | `findDuplicateScenes`、`mergeScenes`、`deleteScene`（默认不动磁盘文件） |
| `Data/StashAPI+Scrape.swift` | `scrapers`、`stashBoxes`、三模式刮削、三种写回 |
| `Data/StashAPI+Tasks.swift` | 能力探测、媒体库路径、`metadataScan` / `generate` / `generateCovers` / `clean` / `autoTag`、`jobQueue` / `findJob` |
| `Data/StashAPI+Packages.swift` | `plugins`、包源、已装/可装、安装、`reloadScrapers`、包类型与字段探测 |
| `Data/StashAPI+Identify.swift` | `identifyScenes`（15s 超时、来源包装、按 introspection 裁剪） |
| `Data/StashAPI+Stats.swift` | `stats()`（20s 超时） |
| `Data/SceneSearch.swift` | 4 路合并搜索、只查 id 的并集 count、60s 缓存、写操作失效 |
| `Data/FilterOptionsCache.swift` | 单飞 + 2 分钟 TTL |
| `Data/BatchTaskCenter.swift` | 串行队列、进度、取消、保留最近 20 条 |
| `Data/SceneBatch.swift` | 100 个 id 一块、逐条 4 路并发、连续 3 块失败中止 |

操作覆盖：FEATURE_MAP 的 **42 个操作**（24 查询 + 18 变更）都有对应方法；另有任务类 mutation（`metadataScan` / `generate` / `generateCovers` / `clean` / `autoTag` / `reloadScrapers`）、`jobQueue`、`plugins`、`configuration`（媒体库路径 / Stash-box / 包源）与 `version`。

实际语义（验收按这些判断）：

- **鉴权**：`ApiKey` 请求头，不用 `Authorization`。
- **换槽**：query 只在链路失败或 5xx 时换另一条地址一次，20s 冷却；mutation 永不重试；401 / GraphQL errors / 解码失败 / not implemented 不换地址。
- **自愈**：`NetHealth` 只统计 `.transport` 失败，连续 2 次 → `AppContainer` 重建 `URLSession` 并记日志；5xx 只换槽，不计入自愈。
- **introspection**：`mutationFields` / `inputFields` / `objectFields` / `SceneFilterType.studios` 按 `StashAPI` 实例缓存，换档案即随会话重建。
- **批量**：`bulkSceneUpdate` 100/块；逐条 `addPlay` 4 路并发；连续 3 块失败中止，成功一块清零。

### 1.3 模型

37 个 struct，覆盖 FEATURE_MAP 的 17 类目标，并额外提供草稿与任务模型：

- `Scene` / `ScenePaths` / `SceneFile` / `SceneCaption` / `SceneGroupMembership` / `SceneGroupLink`
- `Tag` / `Studio` / `Performer` / `Group` / `FindResult` / `FilterOptions` / `PartialDate`
- `SceneFilter` / `SceneSortOption` / `SceneEditDraft`
- `Scraper` / `StashBox` / `ScrapedScene` / `ScrapedPerformer` / `ScrapedStudio` / `ScrapedTag`
- `ScraperPackage` / `PackageSource` / `PackageInstallSpec` / `StashPlugin` / `PluginSetting`
- `Job` / `ScanOptions` / `GenerateOptions` / `AutoTagOptions` / `TaskCapabilities`
- `PerformerDraft` / `StudioDraft` / `GroupDraft` / `LibraryStats` / `IdentifySource` / `IdentifyOptions`

### 1.4 页面（18 个目录 / 50 个文件）

| 里程碑 | 模块 | 内容 | 状态 |
|---|---|---|---|
| M1 | `Features/Login` | 地址 + API Key、连接探测、401/403 中文提示 | 已实现（已编译） |
| M1/M2 | `App/HomeTabs`（`HomeView`） | 四标签：短片 / 收藏 / 资料库 / 设置；每标签独立 `NavigationStack` | 已实现（已编译） |
| M2 | `Features/SceneList` | 双排卡片、搜索、排序、筛选面板、无限滚动、多选批量、返回保位 | 已实现（已编译） |
| M2 | `Features/SceneDetail` | 封面、信息、文件区、复制路径、收藏/已看/重置、默认文件、生成封面、刮削、合并 | 已实现（已编译） |
| M2 | `Features/SceneEdit` | 差异提交、清空字段显式写空 | 已实现（已编译） |
| M3 | `Features/Library` | 标签 / 演员 / 工作室 / 集合四子页、详情、表单、演员合并 | 已实现（已编译） |
| M4 | `Features/Scrape` | 片段 / 名称 / URL 三模式、Stash-box、预览、写回 | 已实现（已编译） |
| M4 | `Features/Duplicates` | phash 距离 + 时长差、分组、保留项、合并、删除 | 已实现（已编译） |
| M4 | `Features/SceneDetail/SceneMergeView` | 搜索并合并短片 | 已实现（已编译） |
| M5 | `Features/Tasks` | 扫描 / 生成 / 清理 / 自动打标签、5 秒轮询、文件夹多选 | 已实现（已编译） |
| M5 | `Features/Plugins` | 插件列表与启停状态（只读，不在移动端改配置） | 已实现（已编译） |
| M5 | `Features/ScraperPackages` | 已装 / 可装、依赖补齐、安装轮询、装完重载 | 已实现（已编译） |
| M6 | `Features/Settings` | 外观、语言、隐私、网络、档案、任务/插件/包入口、媒体库工具、排查、关于 | 部分实现（已编译）——**无「新增档案」入口** |
| M6 | `Features/Lock` | 自动验证、失败重试、解困出口、禁止下滑关闭 | 已实现（已编译） |
| M6 | `Features/NetLog` | 实时日志、复制全部、清空 | 已实现（已编译） |
| M7 | `Features/Diagnostics` | 档案、版本、选路、延迟、性能（首帧 / 首屏） | 已实现（已编译） |
| M8 | `Features/Identify` | 来源多选、文件夹多选、选项按 introspection 裁剪 | 已实现（已编译） |
| M8 | `Features/Stats` | 13 张指标卡片 | 已实现（已编译） |
| — | 收藏的演员 / 工作室子页 | Flutter 有三子页；原生只有短片收藏（`SceneListView(mode: .favorites)`） | 未实现 |
| — | `Features/Releases` | 拉 GitHub Releases | 未实现 |

### 1.5 测试清单（19 个文件 / 23 个 suite / 143 个用例）

| 文件 | 用例 | 覆盖点 |
|---|---|---|
| `GraphQLTransportTests.swift` | 4 | 200+data 解码、`ApiKey` 请求头、401 映射、GraphQL errors、`data: null` |
| `JSONValueTests.swift` | 3 | 标量 / 嵌套 / 字面量编码 |
| `KeychainStoreTests.swift` | 1 | 写 / 读 / 覆盖 / 删除 |
| `URLNormalizerTests.swift` | 8 | 补协议、去斜杠、路径前缀、展示主机；`ServerProfile` 槽位与 Keychain account |
| `SettingsStoreTests.swift` | 6 | 档案落盘、偏好与语言持久化、删除回退、坏档恢复、同 UUID 更新 |
| `L10nTests.swift` | 7 | 系统语言回落、缺翻译回落中文、758 条、插值 `{key}` 与缺参、语言名、rawValue |
| `LaunchMetricsTests.swift` | 3 | 首帧/首屏换算、重复打点幂等、毫秒取整 |
| `NetHealthTests.swift` | 4 | 阈值 2、冷却 20s、成功清零、reset |
| `NetLogTests.swift` | 3 | 500 条淘汰、清空、导出文本 |
| `SceneDecodingTests.swift` | 8 | 卡片字段、缺失字段容错、封面回退、文件名、分辨率阈值、演员年龄 |
| `SceneEditDraftTests.swift` | 16 | 筛选 JSON 形状与激活计数、排序比较、空日期排序、编辑差异与清空语义 |
| `SceneBatchTests.swift` | 7 | 100 分块、4 路并发分组、批量字段形状、目标筛选；另有 `FormattersTests` |
| `LibraryDraftTests.swift` | 6 | 演员/工作室/集合新建与编辑差异、清空 null / 空串、别名拆分 |
| `StashAPISceneTests.swift` | 8 | FindScenes 请求体、筛选 `studios`、变更不重试、5xx 换槽、not implemented |
| `StashAPILibraryTests.swift` | 8 | 详情字段裁剪、删除 mutation 回退、合并/更新请求体、标签分页 |
| `StashAPIScrapeTests.swift` | 15 | 刮削器/Stash-box、三模式、写回并集与重名跳过、去重/合并/删除 |
| `StashAPITaskTests.swift` | 24 | 能力探测、扫描/生成/清理/打标签请求体、队列解码、路径回退、包探测与安装 |
| `StashAPIIdentifyTests.swift` | 6 | 新旧来源包装、选项裁剪、`paths` 下发、来源选择 |
| `StatsTests.swift` | 6 | `group_count ?? movie_count`、数字/体积/时长格式化、15 字段请求 |

未覆盖：**39 个页面的 UI 测试与真机验证**（Codemagic #10 只覆盖编译与数据层单元测试，SwiftUI 视图没有测试兜底）、真实网络与真实 Stash 服务端、VoiceOver、性能指标。`StashAPI` 的 401 / GraphQL error 不换槽目前只在 `StashError.allowsAlternativeAddress` 层间接覆盖，建议补显式请求级断言。

> **识别来源语义（勿误判为「改测试绕过」）**：`hasSource` / `buildSources` 已按 Flutter 语义对齐——`hasSource` 只看勾选集合是否非空（`Features/Identify/IdentifyModel.swift:43-45`），`sources` 由**已加载**的刮削器 / Stash-box 列表过滤生成（`:52-61`）。Flutter 的 `_hasSource` / `_buildSources` 与此一一对应；「勾了但列表未加载」时 `hasSource == true` 而 `sources` 为空，是有意对齐的行为，不是测试放宽。

### 1.6 横切能力

| 能力 | 实现位置 | 状态 |
|---|---|---|
| 链路自愈 | `Core/Network/NetHealth.swift` + `App/AppContainer.swift:62-75` | 已实现（已编译） |
| 批量任务中心 | `Data/BatchTaskCenter.swift` | 已实现（已编译） |
| 鉴权图片 + 降采样 + 200 MB LRU | `Core/Support/RemoteImage.swift` | 已实现（已编译） |
| 安全模式打码 | `RemoteImage` 渲染层，单层模糊 + 锁角标 + 长按查看 | 已实现（已编译） |
| 快照遮挡 + 生物锁 | `App/StashGoApp.swift:40-99`、`Core/Support/BiometricAuthenticator.swift`、`Features/Lock` | 已实现（已编译） |
| 三语切换 | `Core/Storage/AppLanguage.swift`、`Core/Support/L10n.swift`、`RootView` 的 `locale` + `.id` | 已实现（已编译） |
| 文案 758 条 | `L10n` 的 `en` / `ja` 各 758 条 + `Resources/Localizable.xcstrings` 758 条 | 已实现（已编译） |
| 启动与 signpost | `Core/Support/PerformanceMetrics.swift` | 已实现（已编译） |
| 无障碍语义 | 卡片/折叠/信息行/日志/任务/统计合并朗读、图标隐藏、Toast 播报 | 部分实现（已编译）——全量 VoiceOver 走查未做 |
| 网络日志 | `Core/Network/NetLog.swift`（500 条环形）+ `Features/NetLog` | 已实现（已编译） |

---

## 2. 与 Flutter 版的有意差异

逐条给出代码位置，均可静态核对。

| 项 | Flutter 版 | 原生版 | 位置 | 状态 |
|---|---|---|---|---|
| 编辑写回 | 「非空才提交」，清空标题/日期/工作室不生效 | 差异比较；清空会提交空串、空数组、`studio_id: null`；`tag_ids` 仍是全量替换；集合成员未读到时不提交 | `Domain/SceneEditDraft.swift:82-135` | 已实现（已编译） |
| 返回保持位置 | 刷新时清空列表再恢复偏移 | 不提前清空 `items`，成功后再替换；位置靠「不清空 + 元素 id 不变」自然保持，只有排序/筛选/搜索变化才用 `reloadToken` + `ScrollViewReader` 回顶（不再用每帧回写 `@State` 的 `scrollPosition(id:)`）；下拉刷新只替换首屏 | `Features/SceneList/SceneListModel.swift:158-195`、`SceneListView.swift:68-98` | 已实现（未编译，本环境无 Xcode） |
| 标签列表 | `allTags()` 一次拉全量 + 客户端过滤 | 服务端分页 + `q` 搜索，每页 100 | `Data/StashAPI+Tags.swift:18-33` | 已实现（已编译） |
| 集合删除 | 没有删除入口 | 同样不提供 `GroupDestroy`，只编辑 | `Features/Library/GroupDetailView.swift:4` | 已实现（已编译） |
| 选路 | `NetHealth` 阈值 2 / 冷却 20s；**无双侧测速** | 同语义：`NetHealth` 计数 + `StashAPI` 单次换槽；无自动选路 | `Core/Network/NetHealth.swift`、`Data/StashAPI.swift:226-232` | 已实现（已编译） |
| 图片基址 | `imageUrl` 用 `StashApi.baseUrl`（当前选路生效的地址） | 固定用档案首选地址（内网优先），不随运行期换槽 | `Domain/ServerProfile.swift:38-40`、`Core/Support/ImageURL.swift:7-25` | 已实现（已编译） |
| 插件查询失败 | 吞异常返回空列表，页面误显示「未安装」 | 抛错 + 重试；字段缺失时退回精简选择集 | `Data/StashAPI+Packages.swift:27-50` | 已实现（已编译） |
| 任务列表 | 只有状态文字 | 运行中多一条进度条，数据仍来自 `jobQueue.progress` | `Features/Tasks` | 已实现（已编译） |
| 安装守卫 | introspection 为空判为不支持 | 为空时按「可能支持」继续尝试；有字段集合时一致 | `Data/StashAPI+Packages.swift:191-203`、`Domain/TaskModels.swift:185-187` | 已实现（已编译） |
| 生物锁开关 | 设备不支持时整行禁用 | 允许关掉手上开关，只禁止再打开 | `Features/Settings/SettingsView.swift:58-72` | 已实现（已编译） |
| 文案 | 695 条 × 3 | 758 条 × 3（695 迁移 + 63 原生） | `Core/Support/L10n.swift:11`、`Resources/Localizable.xcstrings` | 已实现（已编译） |
| 自绘粘贴菜单 | `zh_toolbar.dart` | 不迁移，用系统菜单 | — | 有意不做 |
| 视频播放 | 无 | 无 | — | 有意不做 |

---

## 3. 规格漂移复核（上一版 9 条）

### 3.1 逐条结论

| # | 漂移项 | 本轮结论 | 证据 |
|---|---|---|---|
| 1 | 6 路并发 | **已修正，无残留** | `ARCHITECTURE.md:93` 是全仓唯一出现「6 路」的位置，且原文是更正说明（「文档早先写的『6 路并发』与实现不符，已在此更正」），不是残留口径；`FEATURE_MAP.md:181` 写「100/块 / 逐条 4 路」；代码 `SceneBatch.chunkSize=100`、`perIDConcurrency=4`、`consecutiveFailureLimit=3`（`Data/SceneBatch.swift:10-13`） |
| 2 | 8 个 REST 辅助 | **已修正** | `FEATURE_MAP.md:100` 有「规格修正（M5）」：改为 10 个 GraphQL 操作并逐个标注 query/mutation。核对 Flutter：`configuration`（`lib/api/stash_api.dart:516`）、`installPackages`（`:930`）、`version`（`:211`）、`metadataScan`（`:222`）、`generate`（`:268`）、`clean`（`:464`）、`autoTag`（`:479`）、`jobQueue`（`:606`）、`plugins`（`:632`）、`reloadScrapers`（`:965`），全部是 GraphQL |
| 3 | 全局 Router | **已修正** | `ARCHITECTURE.md:142-166` 改为「功能各自持有 `NavigationStack` + 强类型路由」；代码有 `SceneRoute`（`Features/SceneList/SceneListView.swift:4`）与 `LibraryRoute`（`Features/Library/LibraryView.swift:251`） |
| 4 | GraphQL 客户端形状 | **已修正** | `ARCHITECTURE.md:27-56` 已改为实际类型 `GraphQLRequest` / `GraphQLTransport` / `StashAPI.request`；`:62` 的 `FieldSet` 改为 introspection 缓存方法名；`:184` 的 `GraphQLClient` 改为 `URLProtocol` 桩。全仓无 `GraphQLClient` / `GraphQLOperation` / `FieldSet` |
| 5 | String Catalog | **已修正** | `Resources/Localizable.xcstrings` 存在，`strings` 758 条、`sourceLanguage` = `zh-Hans`、无缺翻译条目；`project.yml:31` 已把 `Resources` 加入 sources；文档统一为 758 |
| 6 | NetRouter / 延迟探测 | **已修正** | 全仓无 `NetRouter`；`ARCHITECTURE.md:69-73` 明说「没有双侧测速/自动选路」；实际是 `Core/Network/NetHealth.swift`（阈值 2 / 冷却 20s） |
| 7 | Domain 引 SwiftUI | **未修正** | `ARCHITECTURE.md:15` 仍禁止 Domain 引用 SwiftUI；`Domain/ServerProfile.swift:2` 仍 `import SwiftUI`（为 `Appearance.colorScheme` 返回 `ColorScheme?`）。按要求不改代码，保留为已知问题 |
| 8 | 里程碑编号到 M7 | **已修正** | `README.md:74` 新增 M8 里程碑与验收；`FEATURE_MAP.md:17-42` 有 M8 进度与说明 |
| 9 | M1 清单含 `App/Info.plist` | **已修正** | `README.md` 的 M1 文件树已移除该行，并在代码块后注明「`App/Info.plist` 不随仓库提交，由 XcodeGen 在 `xcodegen generate` 时按 `project.yml` 生成」 |

**汇总：已修正 8 条，仍在 1 条（#7）。**

### 3.2 本轮新发现 / 残留的文档问题

| # | 问题 | 位置 | 实际 |
|---|---|---|---|
| 10 | 文档写「手动锁定地址时不自动切换」 | `ARCHITECTURE.md:74` | 没有手动锁定地址的功能：`grep` 无 `manualLock` / 锁定地址；设置页只有档案切换，没有地址锁 |
| 11 | 错误枚举名过期 | `ARCHITECTURE.md:61` 写 `.unauthorized` / `.notImplemented` / `.timeout` / `.server` | 实际 `StashError` 是 `invalidURL` / `transport` / `http` / `graphQL` / `notImplemented` / `server` / `empty` / `decoding`（`Core/GraphQL/StashError.swift:4-20`） |
| 12 | project.yml「草案」过期 | `ARCHITECTURE.md:209-251` | 实际 `project.yml` 已包含 `Resources`、完整 `schemes`、`SWIFT_EMIT_LOC_STRINGS` 等；§14 仍是 M0 版草案 |
| 13 | 操作数口径不一致 | `FEATURE_MAP.md:13` 写「40 个操作一一对应，另有 2 个包查询辅助」 | 下面的表是 24 查询 + 18 变更 = 42 条，且 40 条里本就含 `InstalledPkgs` / `AvailablePkgs`，再加 2 个是重复计数 |
| 14 | 代码量估算过期 | `FEATURE_MAP.md:11` 写「预计 16～22k，按 M1–M7 交付后复尺」 | 实际 21,612 行，M8 已交付，应去掉「预计」并写实测值 |
| 15 | 持久化描述与实现不符 | `ARCHITECTURE.md:82` 写「写临时文件 + `replaceItemAt`」 | 实际是 `data.write(to:options: .atomic)`（`Core/Storage/SettingsStore.swift:201`） |

### 3.3 另外两个文档声明与实现的偏差（不影响交付，但验收时要知道）

- **String Catalog 不在运行期生效**：全仓没有 `String(localized:)` / `NSLocalizedString`；界面文字全部走 `L10n.t` 的字典查表。catalog 会被编译进 bundle，但当前没有代码读取它。语言切换靠 `settings.language` + `RootView` 的 `.id(language)` + `L10n`，不是靠 catalog。
- **`AppLanguage.system` 的回落（v0.1.0 已修）**：系统语言既非中文也非日文时，`L10n.effectiveCode` 回落英文；但 v0.1.0 的取值来源是 `Locale.current`（iOS 按包内 lproj 解析出的 App 语言），包内只有 en / ja 时中文设备也被解析成 `en`，界面整体英文。现已改为 `Locale.preferredLanguages.first`，中文设备解析为中文，界面 `Locale` 也跟随生效语言（`L10n.systemLocale`），规则与回落策略见 `ARCHITECTURE.md` §9。

---

## 4. 「换槽条件过宽」专项复核

**结论：缺陷已修正。**

代码路径：

1. `StashError.allowsAlternativeAddress` 只对 `.transport` 与 HTTP ≥ 500 返回 true，其余（401/403、GraphQL errors、`notImplemented`、`decoding`、`empty`、`invalidURL`、`server`）返回 false（`Core/GraphQL/StashError.swift:49-61`）。
2. `StashAPI.request` 的换槽守卫是 `guard !isMutation, stashError?.allowsAlternativeAddress ?? true, !attemptedFallback, ...`（`Data/StashAPI.swift:226-232`），因此：
   - mutation 永不重试；
   - 业务错误不换地址；
   - 只有链路失败或 5xx 换一次，且受 20 秒冷却约束（`:231`）。
3. `NetHealth.noteFailure()` 只在 `case .transport` 分支调用（`Data/StashAPI.swift:217-224`），5xx 不计入自愈，符合文档「只统计链路层失败」。

**残留边界（低风险，建议补一条测试）**：当抛出的不是 `StashError` 时，`?? true` 会放行换槽。实际唯一可能是请求体编码失败（`JSONEncoder().encode` 在 `GraphQLTransport.send` 的 `do/catch` 之外），概率极低。若要彻底收紧，把默认值改为 `false`，并补「非 StashError 不换槽」用例。

---

## 5. 明确没做的能力

- **收藏的演员 / 工作室子页**：Flutter `favorites_page.dart` 是三子页，原生只有短片收藏；`Features/` 下无 `Favorites` 目录。
- **Releases 页**：`Features/Releases` 不存在，FEATURE_MAP 标 P2。
- **设置里的「新增档案」**：`saveProfile` 只在 `LoginModel` 调用（`Features/Login/LoginModel.swift:53`），设置页只有切换 / 删除。要建第二个档案，必须先删光现有档案退回登录页。
- **手动锁定地址 / 地址锁定开关**：文档提到，代码没有。
- **视频播放**：两版都不做，有意。
- **UI 测试**：按 ARCHITECTURE §11 不做；数据层回归靠 143 个单元测试。
- **全量 VoiceOver 走查、Instruments 真机剖面**：只做了可观测埋点，没有实测结论。

---

## 6. 验收清单 A：编译与测试（已由 Codemagic #10 验证）

> **已验证**：Codemagic 构建 #10 在 `f2f3043` 上 9 步全部 success，`143 tests in 23 suites passed`、0 失败，产出 `StashGo.app`，`ios-native/build/TestResults.xcresult` 随 artifact 发布（Xcode 27.2 / iOS 26 模拟器）。本节保留本地复现步骤与风险清单，用于环境差异排查。

### 6.1 前置

- macOS 26 + Xcode 26+（#10 实际使用 Xcode 27.2；需要 iOS 26 SDK 与 iOS 26 模拟器 runtime）
- `brew install xcodegen`
- 真机运行前在 target `StashGo` → Signing & Capabilities 选自己的 Team（`project.yml:16` 的 `DEVELOPMENT_TEAM` 故意留空）
- Bundle ID：`com.gtx2090ti.stashgo.native`

### 6.2 命令

```bash
cd ios-native

# 1. 生成工程
xcodegen generate
xcodebuild -list -project StashGo.xcodeproj

# 2. 只编译
xcodebuild build \
  -project StashGo.xcodeproj \
  -scheme StashGo \
  -destination 'platform=iOS Simulator,name=iPhone 17'

# 3. 跑 143 个测试
xcodebuild test \
  -project StashGo.xcodeproj \
  -scheme StashGo \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

`xcodebuild -list` 必须能看到 target `StashGo` / `StashGoTests` 与 scheme `StashGo`；看不到就先修工程定义，不要先改业务代码。

### 6.3 首次编译前的风险预判（#10 已全绿，均未阻塞构建）

> 下表是上一轮在无 Xcode 环境下的预判。Codemagic #10 已在 `f2f3043` 全绿，说明这些点在当前代码上**均未阻塞编译或测试**；保留清单用于本地复现、升级 Xcode 或改 CI 镜像时对照。是否曾针对性改动，以提交记录为准，本文不臆测。

| # | 位置 | 预期现象 | 风险 | 处理 |
|---|---|---|---|---|
| 1 | `project.yml:4-5` iOS 26.0 | `Unable to find a destination matching…` / `iOS 26 SDK not found` | 高（环境类） | 装 iOS 26 runtime；先用 `-destination 'generic/platform=iOS'` 验证编译 |
| 2 | `Core/Support/PerformanceMetrics.swift:65-67` `static let network/image/launch = OSSignposter(...)` | 若本机 SDK 未把 `OSSignposter` 标为 `Sendable`：`static property 'network' is not concurrency-safe because non-'Sendable' type 'OSSignposter' may have shared mutable state` | 中 | 这是本轮新增的真实风险点。SDK 通常标了 `Sendable`；若报错，改 `nonisolated(unsafe) static let`，或把句柄包进 `@unchecked Sendable` 容器 |
| 3 | `App/StashGoApp.swift:5` `@State private var container = AppContainer()` | `call to main actor-isolated initializer 'init(settings:log:)' in a synchronous nonisolated context` | 中 | 存储属性默认值在 nonisolated 上下文求值，而 `AppContainer` 是 `@MainActor`。若报错，在 `StashGoApp.init()` 里构造并标注 `@MainActor`，或改成可选后延迟赋值 |
| 4 | 19 个测试文件的 `@testable import StashGo` | `No such module 'StashGo'` / 链接期 `undefined symbol` | 中 | 需要 test host 与 `ENABLE_TESTABILITY=YES`（Debug 默认开）。`project.yml:56-66` 未显式写 `TEST_HOST` / `BUNDLE_LOADER`，XcodeGen 通常会补；若没补，显式加上 |
| 5 | `Tests/GraphQLTransportTests.swift:33-35` | `capture of non-Sendable … in @Sendable closure` / `main actor-isolated … cannot be referenced` | 中 | `StubURLProtocol.responder` 是 `@Sendable (URLRequest) throws -> …`，闭包里直接调 `#expect`。若报错，把断言移到测试体：闭包只把请求存进受锁保护的变量 |
| 6 | `Core/Support/L10n.swift:58` `nonisolated(unsafe) static var current` | 已编译通过；Swift 6 下仍是未检查的数据竞争 | 中（稳定性） | 主线程写、多线程读。建议改成 `OSAllocatedUnfairLock` 保护，或改成 `@MainActor` 并提供快照读；至少在 TSan 下跑一轮 |
| 7 | `Tests/KeychainStoreTests.swift`、`SettingsStoreTests` 写 Keychain | `OSStatus -34018`（`errSecMissingEntitlement`） | 中 | 模拟器 + host app 通常可用，CI 无签名会失败；属于环境问题，报告里要区分 |
| 8 | `Resources/Localizable.xcstrings` | catalog 编译警告 / 占位符不匹配 | 低-中 | 文件是合法 JSON，758 条均有 `en` / `ja`；但 `{key}` 模板不是 `%@`，Xcode 可能提示格式占位符问题，按警告处理即可 |
| 9 | 4 个测试桩状态类（`SceneStubState` / `LibraryStubState` / `ScrapeStubState` / `TaskStubState`）+ `TestClock` | 编译通过；并发读写导致偶发失败 | 中（不稳定） | 都是 `@unchecked Sendable` + 可变数组，`URLProtocol` 回调线程与测试体并发。若偶发，加锁或每个用例独立状态 |
| 10 | `Core/Support/RemoteImage.swift:6` `LoadedImage: @unchecked Sendable` | 编译通过；`UIImage` 跨线程无检查 | 低 | 只在 `Task.detached` 解码后回传，建议真机 + TSan 观察 |
| 11 | `Core/Support/L10n.swift`（1,642 行，6 块字典） | 类型检查变慢，极端时 `expression too complex` | 低 | 已分块，通常可过；若超时，把字面量拆成更多小块或改成 JSON 资源 |
| 12 | `Tests/` 共 143 个用例、多个 `@Suite(.serialized)` | 测试时长偏长 / 串行套件互相等待 | 低 | 预期；先看失败再看耗时 |

### 6.4 三个重点专项

| 专项 | 仓库实际 | 验收结论 |
|---|---|---|
| `OSSignposter` 静态实例的 Sendable | **真实存在**：`PerformanceMetrics.swift:65-67` 三个 `static let`；被 `GraphQLTransport.send`（nonisolated）与 `RemoteImageLoader.decode`（nonisolated static）调用 | **已在 #10 通过**，说明当前 SDK 下 `OSSignposter` 是 `Sendable`；保留为升级 Xcode / 换 SDK 时的观察点，不需要 `nonisolated(unsafe)` |
| `nonisolated(unsafe)` | 生产代码 1 处：`L10n.current`（`Core/Support/L10n.swift:58`）；测试 1 处：`GraphQLTransportTests.swift:106` | 已编译通过，但仍是明确的并发豁免。生产侧建议加锁；测试侧建议隔离桩状态 |
| catalog 是否随 `.environment(\.locale)` 切换 | `RootView` 注入了 `.environment(\.locale, settings.language.locale ?? .autoupdatingCurrent)` 并 `.id(settings.language)`（`App/StashGoApp.swift:64-65`）；但界面文案走 `L10n` 字典，catalog 运行期未被读取（无 `String(localized:)`） | **不能按「catalog 切换」验收**。应验收「切语言后 L10n 文案即时变化 + 系统控件跟随 locale」；同时检查 `system` 模式在非中/日设备上的英文回落混排 |

### 6.5 通过标准

- `xcodegen generate` 无错，`xcodebuild -list` 出现两个 target 与 `StashGo` scheme。
- `xcodebuild build` 零 error；warning 逐条记录（M7 才要求清零）。
- `xcodebuild test` **143 个用例 / 23 个 suite 全绿**，Keychain 相关断言不得因环境跳过。
- 任何失败先贴 `xcodebuild` 原始报错，再按 6.3 顺序定位，不要先改业务逻辑。
- **以上四项已在 Codemagic #10（`f2f3043`）全部达成**；本地复现只需确认环境差异。

---

## 7. 验收清单 B：真机逐项（M1–M8）

> 所有条目代码已编译，143 个 `@Test` 全绿（Codemagic #10）；下表状态是「代码 + 单元测试」层面的判断。**39 个页面没有 UI 测试、没有真机验证**，真机结果一律待实测。

### 7.1 M1：登录、档案、Keychain

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M1-1 | 内网地址 + API Key 登录 | 显示 `已连接 · Stash <版本>`，延迟有值 | P0 | 已实现（已编译） |
| M1-2 | 错误 API Key | 「API Key 无效（401/403）…」而非英文原文 | P0 | 已实现（已编译）；仅 HTTP 401/403 命中，若服务端用 200 + GraphQL error 表达鉴权失败，会退化为英文原话 |
| M1-3 | 杀掉重开 | 仍是已登录，档案与地址都在 | P0 | 已实现（已编译） |
| M1-4 | 双地址，关 Wi-Fi 后操作 | 下次请求失败后切外网，诊断页显示槽位 | P0 | 已实现（已编译）；无 NWPathMonitor，不会「断开即切」 |
| M1-5 | 外网地址错、内网正常 | 一次失败后切回内网，20s 内不反复 | P0 | 已实现（已编译） |
| M1-6 | 服务端返回 5xx | 换另一条地址重试一次 | P0 | 已实现（已编译） |
| M1-7 | 服务端返回 GraphQL error / 解码失败 | **不换地址**，直接报错 | P0 | 已实现（已编译） |
| M1-8 | 超时改 12s / 40s 后杀进程重开 | 仍是 12/40 | P0 | 已实现（已编译） |
| M1-9 | 切换档案 | 主界面标题、地址、列表随之重建 | P0 | 已实现（已编译） |
| M1-10 | 在设置里新增第二个档案 | 能新增并保留两个 | P1 | **未实现**（无入口） |
| M1-11 | 左滑删除档案 | 档案消失，Keychain 条目一并删除 | P1 | 已实现（已编译）；Keychain 清理需调试器或重复添加同 UUID 验证 |
| M1-12 | Keychain 写入失败 | 设置页提示「本地存储不可用」，仍可登录 | P1 | 部分实现（已编译）——只覆盖写入失败；`apiKey(for:)` 读取失败静默返回空串，不置位 |
| M1-13 | `profiles.json` 损坏 | 不崩，改名 `profiles.corrupt.json` | P2 | 已实现（已编译） |
| M1-14 | 外观三档 | 即时生效、重启保持 | P2 | 已实现（已编译） |

### 7.2 M2：短片主链路

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M2-1 | 列表首屏两列卡片，封面/分辨率/时长/字幕角标齐全 | 不裁切、不掉帧 | P0 | 已实现（已编译） |
| M2-2 | 滚到底自动续页 | 倒数第 5 个预取，翻 200 条不乱序 | P0 | 已实现（已编译） |
| M2-3 | 进详情改完返回 | 列表停在原位、内容已更新、不闪白 | P0 | 已实现（已编译） |
| M2-4 | 搜索演员/标签/工作室/标题 | 结果与 Flutter 一致，总数不虚高 | P0 | 已实现（已编译） |
| M2-5 | 筛选多选后刷新、重置清空 | 工作室用 `studios` + `INCLUDES` | P0 | 已实现（已编译） |
| M2-6 | 详情复制路径、收藏、已看/重置、默认文件 | 到 Web UI 复核一致 | P0 | 已实现（已编译） |
| M2-7 | 只改标题后保存 | 抓包只有 `title` 一个字段 | P0 | 已实现（已编译） |
| M2-8 | 清空日期/标题/工作室后保存 | 服务端真的变空（`studio_id: null`） | P0 | 已实现（已编译）；日期清空提交的是空串，Stash 是否接受需实测，若报错要改成不传或显式 null |
| M2-9 | 多选批量收藏/评分/标签 | 100/块、Web UI 一致；连续失败 3 块中止 | P0 | 已实现（已编译） |
| M2-10 | 批量标记已看 | 4 路并发、进度可见、可取消 | P0 | 已实现（已编译） |

### 7.3 M3：资料库

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M3-1 | 四子页翻页；切页签再回来 | 停在原位且数据不重拉 | P1 | 已实现（已编译） |
| M3-2 | 标签列表 | 服务端分页 + 搜索；对照 Flutter 是全量 + 本地过滤 | P1 | 已实现（已编译） |
| M3-3 | 演员详情六组折叠 | 与 Flutter 同屏一致 | P1 | 已实现（已编译） |
| M3-4 | 新建演员/工作室/集合 | 回到列表能看到新条目 | P1 | 已实现（已编译） |
| M3-5 | 编辑演员只改简介 | 抓包只有 `details`；清空后服务端变空 | P1 | 已实现（已编译） |
| M3-6 | 工作室清空上级 | 服务端 `parent_studio` 为空，不报错 | P1 | 已实现（已编译） |
| M3-7 | 演员合并 | 源条目消失，短片/标签归并，列表刷新 | P1 | 已实现（已编译） |
| M3-8 | 删除演员/工作室 | 二次确认，返回列表条目消失 | P1 | 已实现（已编译） |
| M3-9 | 收藏页的演员 / 工作室子页 | 与 Flutter 三子页一致 | P1 | **未实现**（只有短片收藏） |

### 7.4 M4：刮削与去重

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M4-1 | 短片/演员/工作室详情的刮削入口 | 位于正文（标题下按钮行 / 子工作室下方按钮，同 Flutter），打开对应模式 | P1 | 已实现（入口位置改动未编译） |
| M4-2 | 片段/名称/URL 三模式 | 刮削器与 Stash-box 列表正确 | P1 | 已实现（已编译） |
| M4-3 | 预览与应用图片开关 | 字段顺序与 Flutter 一致 | P1 | 已实现（已编译） |
| M4-4 | 写回短片 | 空字段不写、工作室保留、标签并集、演员按名复用 | P1 | 已实现（已编译） |
| M4-5 | 写回演员 | 本地名字不被覆盖、别名拆 `alias_list` | P1 | 已实现（已编译） |
| M4-6 | 重名演员 | 只跳过 `name`，其余写入并提示 | P1 | 已实现（已编译） |
| M4-7 | 短片合并 | 源消失，文件与播放记录归并 | P1 | 已实现（已编译） |
| M4-8 | 去重 | 距离/时长差可调，合并后重新搜索，删除只删库记录 | P1 | 已实现（已编译） |
| M4-9 | 404 / not implemented / 超时 | 中文可读提示 | P1 | 已实现（已编译） |

### 7.5 M5：任务、插件、刮削器包

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M5-1 | 扫描范围 | 列出服务端媒体库路径，可多选 | P2 | 已实现（已编译） |
| M5-2 | 扫描/生成/清理/自动打标签 | 5 秒内出现在任务列表并推进 | P2 | 已实现（已编译） |
| M5-3 | 生成选项 | 只下发开启字段，与 Web UI 对应 | P2 | 已实现（已编译） |
| M5-4 | 老版本无 Job | 显示「无任务系统」而不是报错 | P2 | 已实现（已编译） |
| M5-5 | 插件列表 | 名称/版本/启停状态/任务与钩子数量（只读，与 Flutter 一致） | P2 | 已实现（已编译） |
| M5-6 | 削刮器包 | 已装/可装、排序、搜索、依赖补齐确认 | P2 | 已实现（已编译） |
| M5-7 | 安装完成 | 已装列表自动刷新，刮削源出现新刮削器 | P2 | 已实现（已编译） |
| M5-8 | 生成封面入口 | 短片详情正文按钮与列表多选都会建后台任务 | P2 | 已实现（入口位置改动未编译） |

### 7.6 M6：隐私、语言、日志

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M6-1 | 安全模式 | 卡片/详情/资料库图片单层模糊 + 锁角标 | P1 | 已实现（已编译） |
| M6-2 | 长按打码图 | 当前视图临时清楚，退出重进恢复 | P1 | 已实现（已编译） |
| M6-3 | 多任务界面缩略图 | 看不到内容（`inactive` 即遮挡） | P1 | 已实现（已编译） |
| M6-4 | 生物锁冷启动 | 直接弹锁屏，Face ID/指纹/密码通过后进入 | P1 | 已实现（已编译） |
| M6-5 | 回前台 | 重新验证；控制中心下拉（inactive）不重复弹 | P1 | 已实现（已编译） |
| M6-6 | 设置「立即锁定」 | 立刻回锁屏 | P1 | 已实现（已编译） |
| M6-7 | 设备无生物识别 | 锁屏给说明 + 「关闭保护并进入」二次确认 | P1 | 已实现（已编译） |
| M6-8 | 三语切换 | 设置/锁屏/日志/诊断/标签页即时变化 | P2 | 部分实现（已编译）——页面已迁移，未收录回落中文；全量走查未做 |
| M6-9 | 网络日志 | 实时条目、复制全部、清空；不含 API Key | P2 | 已实现（已编译） |
| M6-10 | 法语等第三方系统语言 | 不应出现英文文案 + 法语系统控件混排 | P2 | 待实测（已知 `effectiveCode` 对非中/日回落英文） |

### 7.7 M7：文案、无障碍、性能

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M7-1 | 758 条文案齐备 | `L10nTests` 盯住条数；无空文本 | P2 | 已实现（已编译） |
| M7-2 | VoiceOver | 卡片一条读出、折叠报展开、打码图可双击查看 | P2 | 部分实现（已编译）——语义已加，全量走查未做 |
| M7-3 | 动态字体最大 | 卡片标题最多两行、工具栏不截断 | P2 | 待实测 |
| M7-4 | 冷启动到首屏 ≤ 1.5s | 诊断页两段打点有数值 | P2 | 待实测（打点已实现） |
| M7-5 | Instruments 过滤 | 能看到 `network` / `image` / `launch` 区间 | P2 | 待实测（signpost 已实现） |

### 7.8 M8：识别、统计、自愈

| # | 检查项 | 预期 | 优先级 | 状态 |
|---|---|---|---|---|
| M8-1 | 批量识别：只勾 Stash-box | 抓包 `sources` 为 `[{source:{stash_box_endpoint:…}}]` 且带 `options`（`hasSource` / `sources` 语义见 1.5 注） | P1 | 已实现（已编译） |
| M8-2 | 指定文件夹但未勾选 | 本地拦截，不发请求；勾两个目录后 `paths` 只有两条 | P1 | 已实现（已编译） |
| M8-3 | 统计 13 项 | 与 Web UI / Flutter 同值；下拉刷新；断网显示可读错误 | P1 | 已实现（已编译） |
| M8-4 | 断网连续两次请求 | 日志出现「查询链路失败…重建会话」；恢复后正常 | P1 | 已实现（已编译） |
| M8-5 | 切 English / 日本語 | 识别、统计、批量提示、错误 toast 跟随 | P1 | 部分实现（已编译）——插值文案已迁移，Core/Data 兜底错误串仍是中文 |

---

## 8. 结论与下一步

**交付判断**：M1–M8 的功能范围基本写齐，数据层与页面覆盖度接近 FEATURE_MAP，测试从 21 个增加到 143 个；**已在 Codemagic #10（`f2f3043`）编译通过、143 个 `@Test` / 23 个 suite 全绿**（Xcode 27.2 / iOS 26 模拟器），产出 `StashGo.app` 与 `TestResults.xcresult`。但 **39 个页面仍无 UI 测试、无真机验证**，因此当前可交付「编译通过的源码 + 单元测试 + 验收方案」，还不能证明「真机可用」。

建议顺序：

1. **本地复现构建**：Mac 上跑 6.2 的三条命令，确认与 #10 一致；CI 已绿，重点转向环境差异与 warning。
2. **修最后 1 条漂移**：#7 把 `Appearance.colorScheme` 移出 Domain 或明确豁免（按要求本轮未改代码）。`#4` 与 `#9` 已修正。
3. **补两条测试**：非 `StashError` 不换槽（收紧 `?? true`）；`StashAPI` 的 401 / GraphQL error 不换槽显式断言。
4. **补两个缺口**：收藏的演员/工作室子页、设置里的新增档案入口。前者是 FEATURE_MAP 唯一未做的页面类别，后者影响多档案的实际可用性。
5. **真机按 M1→M8 验收**：每项记录「通过 / 失败 / 阻塞」，性能与无障碍项标「待实测」；**39 个页面逐一上真机，UI 没有测试兜底**。

统一表述建议：**「已实现（已编译）—— 源码完成，Codemagic #10 编译与 143 个单元测试全绿；39 个页面未做 UI/真机验证」**。
