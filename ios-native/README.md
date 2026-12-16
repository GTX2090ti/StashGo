# StashGo for iOS（原生）

`ios-native/` 是 StashGo 的原生 iOS 实现：**SwiftUI + Swift 6，最低 iOS 26，零第三方依赖**，目标是与同仓库的 Flutter 版（`lib/`，21,059 行 Dart）功能对齐，交互按 iOS 原生习惯重做，而不是照搬 Flutter 的控件树。

**当前状态：M1～M8 代码已落地（工程骨架、GraphQL 数据层、登录/多档案/Keychain、短片列表 / 详情 / 编辑、资料库四个子页与演员合并、刮削与去重、批量识别、统计、任务 / 插件 / 削刮器包、安全模式 / 生物锁 / 三语切换 / 网络日志 / 链路自愈、758 条 String Catalog 与启动打点），全部未在 macOS / Xcode 下编译验证。** 代码在 Linux 上写成，没有 Swift 工具链；第一次构建要按下面的步骤跑，遇到报错贴回来即可。

- [ARCHITECTURE.md](ARCHITECTURE.md) —— 分层、GraphQL 客户端、状态管理、存储与安全、并发模型、构建方式
- [FEATURE_MAP.md](FEATURE_MAP.md) —— Flutter → 原生 的逐项对照：40 个 GraphQL 操作、17 个模型、39 个页面、优先级与验收口径

## 为什么另起原生实现

| 维度 | Flutter 版 | 原生版 |
|---|---|---|
| 系统集成 | 插件桥接（`local_auth`、`flutter_secure_storage`） | Keychain / LocalAuthentication 直连，无桥接层 |
| 交互质感 | 自绘 Material，手势与滚动物理靠框架 | 系统滚动、手势、转场、Liquid Glass 材质 |
| 安装体积 | 引擎 + Dart AOT，IPA 8.6 MB | 预计 3～5 MB |
| 维护成本 | 一套代码跨端（现已只服务 iOS） | 只服务 iOS，可放心用最新 API |

结论：既然 v1.7.2 已转为 iOS 独享，原生实现不再付出跨端成本，可以换到更短的链路和更好的手感。Flutter 版继续作为功能基准与回归对照，不做删除。

## 技术选型

| 项 | 选择 | 说明 |
|---|---|---|
| 语言 / UI | Swift 6 + SwiftUI | 严格并发（`Sendable`），`@Observable` 做状态 |
| 最低版本 | iOS 26 | 用最新 SwiftUI 容器/导航与系统材质，不做旧版兼容分支 |
| 网络 | `URLSession` + `async/await` | 单一 GraphQL 端点，POST JSON |
| GraphQL | 手写轻量客户端 | 见 ARCHITECTURE：需要按 introspection 裁剪字段，用不上重型 codegen |
| 持久化 | 档案走 JSON 文件，偏好走 `UserDefaults` | 规模小（几个档案、十几个开关），SwiftData 反而重 |
| 密钥 | Keychain（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`） | 对齐 Flutter 版 `first_unlock_this_device` 语义 |
| 生物识别 | `LocalAuthentication` | 面容优先，指纹回退 |
| 图片 | `URLCache` + 自建 LRU（上限 200 MB）+ 降采样 | 对齐 Flutter 版的图片缓存策略 |
| 本地化 | String Catalog（`.xcstrings`）+ `L10n` 运行期查表 | Flutter 侧 695 条文案、3 种语言；默认「跟随系统」：中文（含繁体）→ 中文、日文 → 日文、其他 → 英文 |
| 工程 | XcodeGen（`project.yml`） | 工程文件可审、可 diff，避免 `.xcodeproj` 手改冲突 |
| 测试 | Swift Testing | 数据层用协议注入 mock |

**Bundle ID**：Flutter 版占用 `com.gtx2090ti.stashscrubber`，原生版用 `com.gtx2090ti.stashgo.native`，两版可同时装在手机上做对照。

## 目录规划

```
ios-native/
├── project.yml                  # XcodeGen 工程定义
├── README.md  ARCHITECTURE.md  FEATURE_MAP.md
├── Resources/                   # Localizable.xcstrings（758 条，zh-Hans + en + ja）
├── App/                         # App 入口、根路由、依赖装配、链路自愈装配
├── Core/
│   ├── GraphQL/                 # 请求构造、错误映射、introspection 裁剪
│   ├── Network/                 # NetHealth（链路失败阈值 / 冷却）与日志
│   ├── Storage/                 # Keychain、档案文件、偏好
│   └── Support/                 # 日期/大小格式化、图片加载与缓存
├── Domain/                      # 模型（Scene / Performer / Studio / Tag / Group …）
├── Data/                        # StashAPI（40 个操作）、筛选选项缓存、任务队列
└── Features/                    # 按页面组织的 SwiftUI 视图 + ViewModel
    ├── Login/ SceneList/ SceneDetail/ SceneEdit/ Scrape/ …
    ├── Performer/ Studio/ Tag/ Group/ Favorites/ Stats/
    └── Tasks/ Plugins/ Settings/ Diagnostics/ Lock/
```

## 里程碑

每个里程碑都以「能在真机上走通这条路径」为验收，不以代码量为准。

| # | 内容 | 验收 |
|---|---|---|
| M0 | 文档、`project.yml`、目录骨架 | `xcodegen generate` 后能在 Xcode 26 打开并编译出空壳 |
| M1 | GraphQL 客户端 + 模型 + 登录/多档案 + Keychain | 输入内网地址与 API Key，显示 Stash 版本号，重启后仍登录 |
| M2 | 短片：双排列表、排序、筛选、无限滚动、详情、编辑、收藏、复制路径 | 翻 200 条不掉帧，返回保持位置；编辑只提交差异字段 |
| M3 | 演员 / 工作室 / 标签：列表、详情折叠、编辑表单、演员合并；收藏页；统计页 | 与 Flutter 版同屏对照，字段与分组一致 |
| M4 | 刮削（片段 / 名称 / URL + Stash-box）、批量识别、短片与演员合并、去重 | 刮削预览字段齐全，写回不覆盖已有标签/工作室 |
| M5 | 任务队列、扫描、生成封面与全量生成选项、插件页、刮削器包页 | 任务进度实时刷新，安装刮削器包后自动重载 |
| M6 | 安全模式（打码 + 快照遮挡）、生物锁、外观与语言、诊断 / 网络日志 | 后台切换器里看不到内容；三语切换即时生效 |
| M7 | 打磨：String Catalog 全量、无障碍标签、性能剖析、测试补全 | 无编译警告；冷启动到列表首屏 ≤ 1.5s（内网） |
| M8 | 收口：插值文案迁移、批量识别页、统计页、链路失败自愈 | 识别提交参数与 Flutter 一致；统计 13 项与 Flutter 同值；断网两次后日志出现「查询链路失败…重建会话」 |

## M1 已落地的文件

```
ios-native/
├── project.yml                      # XcodeGen：App + StashGoTests 两个 target
├── App/
│   ├── StashGoApp.swift             # @main + RootView（有档案进主界面，否则登录）
│   └── AppContainer.swift           # 设置/日志/会话装配，按超时缓存 URLSession
├── Core/
│   ├── GraphQL/JSONValue.swift      # 变量用的最小 JSON 类型（Sendable）
│   ├── GraphQL/StashError.swift     # 错误分类（含 not implemented / 业务失败），单独识别 401/403
│   ├── GraphQL/GraphQLTransport.swift  # 一次 POST，不含重试
│   ├── Network/NetLog.swift         # 环形日志 500 条，不记 API Key
│   ├── Storage/KeychainStore.swift  # AfterFirstUnlockThisDeviceOnly
│   ├── Storage/SettingsStore.swift  # 档案 JSON + 偏好，同步载入
│   └── Support/URLNormalizer.swift  # 对齐 Flutter normalizeBase
├── Domain/ServerProfile.swift       # 档案、AddrSlot、Appearance
├── Data/StashAPI.swift              # actor：选路 + 换槽重试一次 + version()
├── Features/
│   ├── Login/{LoginModel,LoginView}.swift
│   └── Settings/SettingsView.swift  # 外观、隐私开关、超时、档案、存储状态
└── Tests/                           # Swift Testing：地址、JSON、传输、Keychain、设置
```

> `App/Info.plist` 不随仓库提交，由 XcodeGen 在 `xcodegen generate` 时按 `project.yml` 生成（含 ATS、局域网与 FaceID 说明）。

> M1 的「连接诊断」页面在 M2 搬到了 `Features/Diagnostics/DiagnosticsView.swift`，入口在设置 → 排查。

## M2 已落地的文件

```
ios-native/
├── App/AppSession.swift                # 按档案装配 API / 搜索缓存 / 选项缓存 / 批量中心
├── Domain/
│   ├── Scene.swift                     # Scene / ScenePaths / SceneFile / 字幕 / 集合成员
│   ├── LibraryEntities.swift           # Tag / Studio / Performer / Group / FindResult / 年龄推算
│   ├── SceneFilter.swift               # SceneFilterType JSON + 排序项
│   └── SceneEditDraft.swift            # 编辑差异（含清空字段语义）
├── Core/Support/
│   ├── RemoteImage.swift               # 鉴权图片 + ImageIO 降采样 + 200MB LRU
│   ├── ImageURL.swift                  # 对齐 Flutter rewriteImage
│   └── Formatters.swift                # 大小 / 时长 / 日期 / 评分
├── Data/
│   ├── StashAPI+Scenes.swift           # FindScenes / FindScene / SearchIds / UpdateScene /
│   │                                   # BulkSceneUpdate / SceneAddPlay / SceneResetPlayCount
│   ├── StashAPI+Library.swift          # 筛选选项 / 演员 / 标签 / 工作室 / 集合 / 创建
│   ├── SceneSearch.swift               # 4 路合并搜索 + id 并集 count + 60s 缓存
│   ├── FilterOptionsCache.swift        # 单飞 + 2 分钟 TTL
│   ├── BatchTaskCenter.swift           # 串行队列 + 进度 + 取消
│   └── SceneBatch.swift                # 100/块、逐条 4 路并发、连续 3 块失败中止
├── Features/
│   ├── SceneList/                      # 列表 / 卡片 / 筛选面板 / 批量条
│   ├── SceneDetail/                    # 详情
│   ├── SceneEdit/                      # 编辑
│   ├── Shared/                         # 状态视图、选择面板、轻提示、任务列表
│   ├── Diagnostics/                    # M1 的连接诊断搬到设置里
│   └── Home/HomeView.swift             # 四标签：短片 / 收藏 / 资料库 / 设置
└── Tests/                              # 解码、筛选 JSON、差异提交、分块、请求体与错误映射
```

交互与 Flutter 对照：

| 交互 | Flutter 版 | 原生版 |
|---|---|---|
| 列表 | 自适应列数的卡片网格（手机 2 列） | 同列数规则；16:9 封面 + 分辨率 / 时长 / 字幕 / 收藏角标 |
| 排序 | 11 项 + 方向切换 | 系统 Menu，同一组 key 与方向语义 |
| 筛选 | 工作室 / 演员 / 标签多选 + 评分 / O 计数 / 时长 / 分辨率 / 日期 / 收藏 / 封面 | 同字段，多选改成可搜索的全屏面板 |
| 无限滚动 | 距底 400px 加载下一页 | 倒数第 5 个元素出现时预取 |
| 批量 | 后台任务中心，100/块 | 同分块，逐条接口 4 路并发 |
| 编辑 | 非空字段全量提交 | **只提交差异**，清空会显式提交空值 |
| 详情 | 收藏 / 已看 / 重置 / 编辑 / 复制路径 / 默认文件 | 同；标题下操作行放编辑 / 削刮 / 生成封面 / 合并，简介默认折叠；工作室 / 演员 / 标签可点进对应详情 |

与 Flutter 的有意差异（都需要在两版对照时知道）：

1. **编辑写回语义**：Flutter 的编辑页「非空才提交」，把标题 / 日期 / 工作室清空后保存不会生效；原生版按 FEATURE_MAP 的 P0 验收改成差异提交，清空会真的写空。服务端 `tag_ids` 仍是全量替换，集合成员关系只在读到原值时才提交。
2. **返回保持位置**：原生版不靠「清空后恢复偏移」，而是静默刷新不清空列表；排序 / 筛选变化仍回到顶部。
3. **图片基址**：取档案首选的地址（内网优先），不跟随运行期换槽；诊断页只展示真实延迟，不做双侧测速（Flutter 也没有）。

## M3 已落地的文件（资料库）

```
ios-native/
├── Domain/LibraryDrafts.swift           # PerformerDraft / StudioDraft / GroupDraft + 性别 / 环切枚举
├── Data/
│   ├── StashAPI+Performers.swift        # FindPerformer / UpdatePerformer / CreatePerformer /
│   │                                    # DestroyPerformer / PerformerMerge
│   ├── StashAPI+Studios.swift           # FindStudio / UpdateStudio / DestroyStudio
│   ├── StashAPI+Tags.swift              # FindTag / FindTags 分页
│   └── StashAPI+Groups.swift            # FindGroup / GroupUpdate
├── Features/Library/
│   ├── LibraryView.swift                # 四子页分段控件 + 统一路由
│   ├── EntityListModel.swift            # 通用分页 / 排序 / 搜索 / 保位
│   ├── LibraryDetailModel.swift         # 详情加载 / 收藏 / 删除 + 相关短片分页
│   ├── EntityScenesView.swift           # 相关短片两列网格
│   ├── TagListView.swift  TagDetailView.swift
│   ├── PerformerListView.swift  PerformerDetailView.swift  PerformerEditView.swift
│   ├── StudioListView.swift  StudioDetailView.swift  StudioEditView.swift
│   ├── GroupListView.swift  GroupDetailView.swift  GroupEditView.swift
│   └── PerformerMergeView.swift
└── Tests/
    ├── LibraryDraftTests.swift           # 新建跳过默认值、编辑差异、清空 null / 空串
    └── StashAPILibraryTests.swift        # 详情字段裁剪、删除 mutation 选择、合并 / 更新请求体
```

资料库交互对照：

| 交互 | Flutter 版 | 原生版 |
|---|---|---|
| 入口 | 顶部 TabBar 四页 | 分段控件四页；模型由 `LibraryView` 持有，切页签不重拉数据 |
| 标签 | 一次拉全部 + 本地过滤、行式列表 | 服务端分页 + `q` 搜索、行式列表（同字段） |
| 演员 / 工作室 | 至少 3 列网格 + 搜索 + 排序 + 添加 | 同列数规则、同一组排序 key；工作室详情只展示上级 / 子工作室与相关短片（与 Flutter 一致） |
| 集合 | 行式列表：日期 · 工作室 · 短片数 | 同拼接顺序；仅新建 / 编辑（Flutter 也没有删除入口） |
| 详情 | FoldSection 六组 + 相关短片 | 同分组；相关短片每页 30 条、两列 |
| 表单 | 折叠分组、编辑只提交差异 | 系统 Form 分组，字段一致；演员 / 工作室差异提交，集合整份提交 |
| 演员合并 | 搜索源演员多选 → performerMerge | 同；目标演员在列表里置灰不可选 |

与 Flutter 的额外有意差异：

1. **标签列表分页**：Flutter 一次性 `/allTags` 后本地搜索；原生版按名称分页 + 服务端搜索，首屏更快，数据集合一致。
2. **详情返回刷新**：详情 / 表单 / 合并写回后只做静默刷新（按已加载页数重取），不清空列表、不跳顶。
3. **削刮入口**：Flutter 三个详情页都把削刮放在正文，不在顶部工具栏——短片 / 演员是标题下的「编辑 / 削刮」按钮行（短片另有「合并」「清除」），工作室是子工作室下方的「削刮（Stash-box）」按钮；原生版按同样位置接入，短片详情把生成封面 / 合并也并入同一按钮行（工具栏清空），演员 / 工作室工具栏只保留收藏 / 合并 / 删除与编辑；工作室只走 Stash-box 名称匹配。

## M3 验收（真机，逐条对照 Flutter 版）

1. 资料库四个子页都能翻页；切页签再切回来，列表停在原位置且数据不重拉；
2. 演员 / 工作室 / 集合按各自的排序白名单切换排序，服务端不报 `invalid sort`；
3. 演员详情六组折叠字段与 Flutter 同屏对照一致；相关短片总数与列表一致；
4. 新建演员 / 工作室 / 集合后回到列表能看到新条目，筛选面板与合并搜索立即包含它；
5. 编辑演员只改简介时抓包确认只有 `details` 一个差异字段；清空它后服务端真的变空；
6. 工作室清空上级后，服务端 `parent_studio` 为空（不是报错）；
7. 演员合并后源条目消失、短片与标签归并到目标；列表自动刷新；
8. 删除演员 / 工作室有二次确认，删除后返回列表且条目消失。

## M4 已落地的文件（刮削 / 去重）

```
ios-native/
├── Domain/ScrapeModels.swift            # ScrapeKind / ScrapeSource / Scraper / StashBox / Scraped*
├── Data/
│   ├── StashAPI+Scrape.swift            # ListScrapers / stashBoxes / 三模式 Scrape* / 写回与按名复用
│   └── StashAPI+Duplicates.swift        # FindDuplicateScenes / SceneMerge / DestroyScene
├── Features/
│   ├── Scrape/ScrapeModel.swift         # 源加载、片段 / 名称 / URL、预览、写回
│   ├── Scrape/ScrapeView.swift          # 刮削页（短片 / 演员 / 工作室通用）
│   ├── Duplicates/DuplicatesModel.swift # 阈值、分组、保留项、合并 / 删除
│   ├── Duplicates/DuplicatesView.swift  # 去重页（设置 → 媒体库工具）
│   └── SceneDetail/SceneMergeView.swift # 短片合并（详情 → 合并短片）
└── Tests/StashAPIScrapeTests.swift      # 刮削请求 / 写回语义 / 去重 / 合并 / 删除
```

刮削 / 去重交互对照：

| 交互 | Flutter 版 | 原生版 |
|---|---|---|
| 入口 | 短片 / 演员 / 工作室详情正文按钮；设置 → 去重 | 同位置；短片 / 演员详情标题下按钮行、工作室详情子工作室下方按钮；设置 → 媒体库工具 |
| 刮削方式 | 片段 / 名称 / URL（工作室仅名称） | 同；工作室固定名称模式 |
| 刮削源 | 本地刮削器 + Stash-box 列表 | 同；Stash-box 用 `stash_box_index`（endpoint resolver 未实现） |
| 演员片段 | 先取本地演员拼 `performer_input` | 同（`performer_id` 会 not implemented） |
| 预览 | 字段行 + 封面 + 应用图片开关 | 同字段、同开关 |
| 写回短片 | 空字段不写、标签并集、默认保留本地工作室 | 同；`cover_image` 由图片下载转 base64 |
| 写回演员 | 保留本地名字、别名拆 `alias_list`、标签并集 | 同；重名时跳过 name 并提示 |
| 去重 | 距离 0/8/16/24 + 时长差 5/15/30/60 | 同；组内单选保留项后合并 |
| 删除短片 | 二次确认、只删库记录 | 同；`delete_file` / `delete_generated` 均为 false |

M4 与 Flutter 的有意差异：

1. **图片预览**：原生版用 `AsyncImage` 直接拉外部图片；Stash 库内图片仍走带 ApiKey 的 `RemoteImage`。
2. **去重搜索**：与 Flutter 一样不自动执行，必须点「查找重复短片」，避免打开页面就打服务端。
3. **合并确认**：文案与 Flutter 一致，但用系统 Alert；合并成功后自动重新搜索。
4. **错误文案**：404 / not implemented / 超时 / `scraper ... failed to load URL` 都转成中文提示。

M4 验收（真机，逐条对照 Flutter 版）：

1. 演员 / 工作室 / 短片详情正文里的刮削按钮（不在工具栏）都能打开对应模式的刮削页；
2. 片段模式能列出支持 `FRAGMENT` 的本地刮削器，名称模式能列出 Stash-box 与 `NAME` 刮削器；
3. 刮削结果可预览，字段顺序与 Flutter 版一致；应用图片开关生效；
4. 写回短片：已有工作室保留、标签并集、演员按名复用或新建；
5. 写回演员：本地名字不被覆盖、别名拆数组、重名时跳过 name；
6. 刮削失败提示可读（404 / not implemented / 超时）；
7. 短片详情「合并短片」能搜索、多选并合并；
8. 设置 → 媒体库工具 → 去重能查出分组、选保留项、合并后重新搜索；删除只影响库记录。

## M5 已落地的文件（任务 / 插件 / 削刮器包）

```
ios-native/
├── Domain/
│   ├── TaskModels.swift                 # Job / ScanOptions / GenerateOptions / AutoTagOptions / TaskCapabilities
│   └── PackageModels.swift              # ScraperPackage / PackageSource / PackageInstallSpec / StashPlugin
├── Core/GraphQL/GraphQLRequest.swift    # 动态拼装出来的「文档 + 变量」
├── Data/
│   ├── StashAPI+Tasks.swift             # metadataScan / generate / generateCovers / clean / autoTag
│   │                                    # jobQueue / findJob / libraryPaths / 能力探测
│   └── StashAPI+Packages.swift          # plugins / scraperPackageSources / installedPackages /
│                                        # availablePackages / installPackages / reloadScrapers
├── Features/
│   ├── Tasks/TasksModel.swift           # 扫描范围、四类任务提交、5 秒轮询、能力探测
│   ├── Tasks/TasksView.swift            # 任务页（含文件夹多选面板）
│   ├── Plugins/PluginsModel.swift       # 插件加载
│   ├── Plugins/PluginsView.swift        # 插件列表
│   ├── ScraperPackages/ScraperPackagesModel.swift  # 已装 / 可装、依赖补齐、安装轮询
│   └── ScraperPackages/ScraperPackagesView.swift   # 包页（已安装 / 可安装两段）
└── Tests/StashAPITaskTests.swift        # 请求拼装 / 队列解码 / 路径回退 / 包探测与安装 / 纯函数
```

交互对照：

| 交互 | Flutter 版 | 原生版 |
|---|---|---|
| 任务入口 | 设置 → Stash 扫描（任务页内四张卡片） | 设置 → Stash 服务端 → Stash 任务；同样四段（扫描 / 生成 / 清理 / 自动打标签） |
| 扫描范围 | 底部面板多选文件夹 + 搜索 + 全选 | 全屏 sheet 多选 + 搜索 + 全选 / 清空；空选 = 全部文件夹 |
| 版本适配 | introspection 决定显示哪些开关与 mutation 名 | 同；`TaskCapabilities` 一次性探测，`metadataGenerate` / `generate` 自动选 |
| 任务列表 | 每 5 秒刷新，状态中文映射 | 同节奏（`.task` 取消即停），另在运行中显示进度条 |
| 任务失败 | 只有状态文字 | 状态文字 + `error` 文案 |
| 插件 | 名称 / 版本 / 启停 / 描述 / 任务 / 钩子数 | 同字段，另显示设置项数量 |
| 削刮器包 | 已装 / 可装两页、排序、搜索、勾选安装、依赖补齐、装完重载 | 同；分段控件切换，安装前确认框列出依赖 |
| 安装进度 | 轮询 job，2 秒一次、最多 90 次 | 同参数，进度条 + 状态文案 |

M5 与 Flutter 的有意差异：

1. **任务列表带进度条**：Flutter 只显示状态文字；原生版在 `RUNNING` / `READY` 时多一条进度条，数据仍来自 `jobQueue.progress`（老版本没有该字段时整条查询失败，自动退回不带 progress 的选择集）。
2. **插件查询失败会报错**：Flutter 的 `plugins()` 吞掉异常返回空列表，页面会误显示「未安装插件」；原生版抛错并给重试，另在字段缺失时自动退回精简选择集。
3. **安装守卫**：introspection 完全失败（字段集合为空）时按「可能支持」继续尝试安装，Flutter 会直接判为版本不支持。有明确字段集合时两者行为一致。
4. **生成选项分组**：不常用的 7 个开关收进「更多类型」折叠区，字段集合与服务端下发顺序不变。

M5 验收（真机，逐条对照 Flutter 版）：

1. 设置 → Stash 任务：扫描范围能列出服务端配置的媒体库路径，勾选后按钮文案变成「开始扫描（N 个文件夹）」；
2. 提交扫描 / 生成 / 清理（预览）/ 自动打标签后，任务列表在 5 秒内出现新任务并推进状态；
3. 关掉再进任务页，任务列表仍能拉到；老版本（无 Job）显示「无任务系统」提示而不是报错；
4. 生成开关与 Web UI 的 Generate 选项一一对应，抓包确认只下发开启的字段；
5. 设置 → 插件：能列出已装插件、启停状态、任务 / 钩子数量；
6. 设置 → 削刮器包：已安装列表可排序；可安装页能指定索引 URL 并加载，勾选多个包时确认框列出自动补齐的依赖；
7. 安装成功后已安装列表自动刷新，刮削页的源列表出现新刮削器（无需重启容器）；
8. 短片详情正文的「生成封面」按钮与列表多选的「封面」都会创建后台任务。

## M6 已落地的文件（隐私 / 语言 / 日志）

```
ios-native/
├── Core/Storage/AppLanguage.swift        # system / zh / en / ja，rawValue 与 Flutter 一致
├── Core/Support/
│   ├── L10n.swift                        # 中文原文为键的查表 + 语言解析（未收录回落中文）
│   └── BiometricAuthenticator.swift      # LocalAuthentication 封装（.deviceOwnerAuthentication）
├── App/StashGoApp.swift                  # scenePhase 快照遮挡、启动 / 回前台拦截、locale 注入
├── Features/Lock/LockView.swift          # 锁屏页：自动验证 / 重试 / 解困出口
├── Features/NetLog/{NetLogModel,NetLogView}.swift  # 实时日志、复制全部、清空
└── Tests/{L10nTests,NetLogTests}.swift   # 语言解析与回退、日志上限 / 导出格式
```

M6 的隐私与语言交互对照：

| 交互 | Flutter 版 | 原生版 |
|---|---|---|
| 安全模式 | 缩略图模糊（sigma 18）+ 锁角标，长按查看 | 同；`RemoteImage` 统一处理，详情封面 / 卡片 / 资料库图片一起生效 |
| 快照遮挡 | `inactive` 起盖住界面，回前台按需保持 | 同；`scenePhase` 变化驱动遮挡层，先遮再弹锁屏 |
| 生物锁 | `local_auth`（可回退系统密码） | `LocalAuthentication` + `.deviceOwnerAuthentication`，语义一致 |
| 锁屏页 | 自动验证、失败可重试、不允许返回 | 同；`interactiveDismissDisabled`，另加「重新检测」 |
| 解困出口 | 二次确认后关闭保护并进入 | 同；顺序与 Flutter 一致（先关保护再标记已解锁） |
| 回前台策略 | 只有真正进后台才重置，inactive 不重复验证 | 同（仅 `.background` 重置会话标记） |
| 手动锁定 | `resetUnlocked()` | 设置 → 隐私 →「立即锁定」，清标记后根视图立刻补锁屏 |
| 外观 | 浅色 / 深色 / 跟随系统 | 同；`preferredColorScheme` 已在 M1 接通 |
| 语言 | 系统 / 中文 / 英文 / 日文，即时重建 | 同；`.id(语言)` 重建 + `locale` 注入 + `L10n` 查表；初值「跟随系统」，中文设备解析为中文 |
| 网络日志 | 500 条环形、复制全部、清空 | 同；actor 写、页面 1.5 秒轮询快照，条目实时出现 |

M6 与 Flutter 的有意差异：

1. **文案覆盖**：`L10n` 现在收录 758 条（695 条全部来自 Flutter 表，63 条原生独有）；`Resources/Localizable.xcstrings` 是同一份数据的 String Catalog 形态（sourceLanguage `zh-Hans` + `en` / `ja`）。M8 起插值文案也走 `L10n.t`，见 M8 一节。
2. **日志字段**：原生 `NetLog.Entry` 本来就没有 category / title，导出格式为「时间 [级别] 方法 URL · HTTP · 耗时 · 消息」，与 Flutter 的字段顺序不同但信息等价。
3. **生物锁开关**：设备不支持生物识别时，原生版允许把手上的开关关掉（只禁止再打开），Flutter 是整行禁用。
4. **两侧独立测速**：诊断页只显示当前生效地址的实测延迟；LAN / WAN 各自探测 Flutter 版也没有，原生版不造这个能力。

**默认语言（v0.1.0 回归修复）**：偏好初值是 `system`，判定用**设备偏好语言列表**（`Locale.preferredLanguages.first`），而不是 `Locale.current`。后者是 iOS 按包内 lproj 解析出的「App 语言」：包内只有 `en` / `ja` 时，中文设备会被解析成开发区域 `en`，界面整体退回英文（v0.1.0 的实际问题）。规则与 Flutter 的 `effectiveCode` 一致：`zh*`（含 `zh-Hant`）→ 中文原文、`ja*` → 日文、其余语言（英 / 法 / 德…）→ 英文。`project.yml` 的 `Info.plist` 显式声明 `CFBundleLocalizations = [zh-Hans, en, ja]`、`CFBundleDevelopmentRegion = en`（兜底区域保持英文，与回落策略一致）；界面 `Locale` 也由 `effectiveCode` 推出（`L10n.systemLocale`），避免「文案中文 + 系统控件英文」。

M6 验收（真机，逐条对照 Flutter 版）：

1. 开安全模式后，列表卡片、详情封面、演员 / 工作室头像都变模糊并带锁角标；长按单张可看清，退出重进恢复打码；
2. 进后台再从多任务切换器回来，缩略图里看不到任何封面内容；
3. 开生物锁后冷启动直接弹锁屏，Face ID 通过后进主界面；取消验证停留在锁屏页；
4. 从后台回前台会再次要求验证；控制中心下拉（inactive）不会重复弹；
5. 设置 → 隐私 →「立即锁定」立刻回到锁屏；
6. 设备没有可用的面容 / 指纹时，锁屏页给出说明与「关闭保护并进入」（二次确认后进主界面且开关已关）；
7. 外观三档切换即时生效；深色模式下设置、列表、锁屏都正常；
8. 语言切到 English / 日本語：标签页、设置、锁屏、日志、诊断的已收录文案立即变化，未收录的仍为中文；
9. 设置 → 排查 → 网络日志能看到刚才请求的条目，复制全部得到可读文本，清空后列表为空；
10. 中文设备全新安装、不动语言设置，首屏即为中文；把系统语言切成英文再重开，首屏为英文（`system` 的两种解析都必须走通）。

## M7 已落地的文件（文案全量 / 无障碍 / 性能）

```
ios-native/
├── Resources/Localizable.xcstrings      # 758 条：zh-Hans 原文 + en / ja（695 条来自 Flutter）
├── Core/Support/L10n.swift              # 同一份数据的运行期查表（分块字典，避免超大字典字面量）
├── Core/Support/PerformanceMetrics.swift # LaunchMetrics + network / image / launch 三个 signpost
├── App/AppContainer.swift               # 装配时 begin()，记录冷启动起点
├── App/StashGoApp.swift                 # RootView.onAppear 打「首帧」
├── Features/SceneList/SceneListModel.swift # 首次成功加载打「首屏数据」
├── Features/Diagnostics/DiagnosticsView.swift # 新增「性能」区块：启动到首帧 / 首屏数据
└── Tests/{L10nTests,LaunchMetricsTests}.swift # 全量覆盖断言、里程碑换算
```

**文案全量**：`lib/l10n/translations_{en,ja}.dart` 的 695 条按同一套「中文原文为键」约定导入，追加 63 条原生独有文案（锁屏、隐私、网络日志、性能、M8 插值补充），共 758 条；`L10n.stringCount` 与 `L10nTests` 会盯住这个数字，缺翻译会直接断言失败。

**两层策略**：

| 层 | 覆盖 | 说明 |
|---|---|---|
| `L10n.t(中文, 语言)` / 插值重载 `L10n.t(模板, 语言, 参数)` | 全部页面与模型（含 toast / 错误文案，模型侧用 `L10n.current`） | 已逐个调用点改写，切换即时生效；缺参保留 `{key}` 便于发现漏传 |
| `String Catalog` | 与 `L10n` 同源的 758 条（`zh-Hans` 原文 + `en` / `ja`） | 交由 Xcode 编译进 bundle，供后续改用 `String(localized:)` 与系统级本地化 |

M8 已把剩余页面的插值文案（`"… \(value) …"`）全部改成模板 + 参数；`Core` / `Data` 里少数作为兜底的错误串仍保留中文，由各页面上层的 `加载失败：{error}` 等条目包住显示。

**无障碍**：

| 位置 | 处理 |
|---|---|
| 短片卡片 | 合并成一条：标题 / 日期 / 时长 / 分辨率 / 已整理；封面角标整体隐藏；多选时用「已选中」特征 |
| 可折叠区块 | 标题 + 摘要一条读出，展开状态用 selected 特征 |
| 信息行 / 日志行 / 任务行 | 合成一个元素，避免逐个子标签朗读 |
| 装饰性图标 | 统一 `accessibilityHidden(true)`（工具栏按钮都有显式 `accessibilityLabel`） |
| 安全模式 | 打码图读「已打码，长按查看」+ 操作提示，并支持双击执行「查看」 |
| 复选框 / 多选行 | 勾选状态用 selected 特征，图标本身隐藏 |
| 轻提示 | 出现时主动 `AccessibilityNotification.Announcement` 播报 |
| 动态字体 | 卡片与列表用系统字号 + 行数限制，不写死文本高度 |

**性能观测**（真机剖面需要 Mac，这里只把「可观测」做好）：

- 冷启动拆两段：`RootView.onAppear` 记首帧、列表首次成功加载记首屏；诊断页「性能」区块直接显示毫秒数。
- Instruments 过滤条件：subsystem `com.gtx2090ti.stashgo.native`，category `network`（每次请求含解码）、`image`（降采样解码）、`launch`（两个里程碑事件）。
- 已有基础优化：自适应列数、懒加载网格、倒数第 5 个预取、图片降采样 + 200 MB LRU、筛选选项单飞缓存、搜索 4 路合并缓存。

M7 验收（真机）：

1. 切 English / 日本語，逐页走一遍：设置 / 锁屏 / 日志 / 诊断 / 标签页与共享组件必须即时切换；若某页仍是中文，记录该页并用 `L10n.t` 迁移（这是剩余的调用点工作）；
2. VoiceOver 打开后：短片卡片只读一条（标题 + 日期 + 时长 + 分辨率），展开区块会报「已选中」，打码图可双击查看；
3. 动态字体调到最大，卡片标题最多两行、工具栏不截断；
4. 冷启动后进诊断页，「启动到首帧」「首屏数据」有数值；内网环境首屏 ≤ 1.5s（目标值，需真机实测）；
5. Instruments 的 Time Profiler / SwiftUI 模板里能看到 `network` / `image` / `launch` 的区间与事件。

## 在 Mac 上首次编译

前置：macOS 26 + Xcode 26 + `brew install xcodegen`。

```bash
cd ios-native
xcodegen generate                    # 生成 StashGo.xcodeproj
open StashGo.xcodeproj
```

- 真机运行前，在 target `StashGo` → Signing & Capabilities 里选自己的 Team（`project.yml` 里 `DEVELOPMENT_TEAM` 故意留空）。
- 命令行自测（模拟器即可，Keychain 与 URLProtocol 测试都能跑）：

```bash
xcodebuild test \
  -project StashGo.xcodeproj \
  -scheme StashGo \
  -destination 'platform=iOS Simulator,name=iPhone 17'
```

- 只编译不测：`xcodebuild -project StashGo.xcodeproj -scheme StashGo -destination 'generic/platform=iOS' build`

- 本地化检查（默认中文的回归点，路径按实际产物替换）：

```bash
app=/path/to/StashGo.app
plutil -extract CFBundleLocalizations json -o - "$app/Info.plist"   # 期望 ["zh-Hans","en","ja"]
plutil -extract CFBundleDevelopmentRegion raw -o - "$app/Info.plist" # 期望 en（兜底区域）
ls "$app" | grep lproj                                              # 期望 en.lproj / ja.lproj
```

`zh-Hans.lproj` 可能不会出现在产物里：catalog 的源语言条目就是中文原文，xcstringstool 不为它落 `.strings`，而界面文案走 `L10n` 字典、系统控件靠 `CFBundleLocalizations`，都不依赖这个目录。真要让它落盘，得在 `Localizable.xcstrings` 里给 zh-Hans 加显式条目（758 条，暂不做）。

CI（`.github/workflows/ios-native-ipa.yml`）在打包后有一道「校验本地化声明（默认中文）」：断言 `CFBundleLocalizations` 含 `zh-Hans / en / ja`、开发区域为 `en`，并打印包内 lproj 列表。

### Codemagic 云端编译（模拟器，未签名）

仓库根的 `codemagic.yaml` 现在只有 `ios-native-simulator` 一个 workflow（原 Flutter 的 `ios-ipa` 已删除，Flutter 的未签名 IPA 仍由 GitHub Actions 的 `.github/workflows/ios-ipa.yml` 产出）：在 Codemagic 的 macOS 机器上装 XcodeGen、在 `ios-native/` 执行 `xcodegen generate`、针对 scheme `StashGo` 做 `generic/platform=iOS Simulator` 构建，再用 `xcodebuild test` 跑单测。零第三方依赖，因此不配签名凭据、不做 Archive/IPA。

| 项 | 值 |
| --- | --- |
| 机型 | `mac_mini_m2` |
| Xcode | `latest`（必须是 Xcode 26，`project.yml` 的 deploymentTarget 是 iOS 26.0） |
| 触发 | push / PR 到 `main` |
| 关键变量 | `XCODE_PROJECT=StashGo.xcodeproj`、`XCODE_SCHEME=StashGo`、`MIN_IOS_MAJOR=26` |
| 产物 | `ios-native/build/TestResults.xcresult`（仅测试结果，不含 IPA） |

测试步骤不写死机型名：它用 `xcrun simctl list devices available -j` 挑一个已安装且 iOS 版本 ≥ `MIN_IOS_MAJOR` 的 iPhone 模拟器，再按 UDID 指定 `-destination`；镜像升级换了机型也不会断。若该机器上没有 iOS 26 运行时，脚本会直接报 `no iPhone simulator with iOS 26+ runtime found`，而不是抛 xcodebuild 的部署目标错误。

网页端接入步骤（一次性）：

1. 打开 https://codemagic.io/login ，用 GitHub 账号登录并授权 Codemagic GitHub App；仓库若在组织下，还要在 GitHub 的 Settings → Applications → Codemagic 里授予该组织访问权。
2. 登录后 Codemagic 会列出可访问的仓库，勾选 `StashGo` 完成添加（也可以用右上角 **Add application** 再选 GitHub 仓库）。注意本仓库是 Flutter 工程，但**这里不要选 Flutter 预设**——预设会用 `flutter build ipa` 覆盖配置；选 **Other / Build with codemagic.yaml**，让 Codemagic 直接读仓库根的 `codemagic.yaml`。
3. 进入应用的 workflow 列表，只有一条 `Build & test iOS native (SwiftUI, simulator)`（即 `ios-native-simulator`）。
4. 首次构建：右上角 **Start new build** → 分支选 `main`（或当前开发分支）→ workflow 选 `ios-native-simulator` → **Start build**。之后向 `main` push 或提 PR 会自动触发。
5. 在构建页看 5 个步骤：`Show toolchain`（应打印 Xcode 26.x）、`Install XcodeGen`、`Generate Xcode project`、`Build app for iOS Simulator`、`Run unit tests on iOS Simulator`。失败时先看 xcodebuild 报错，再下载 `TestResults.xcresult` 用 Xcode 打开定位具体用例。

> 状态：这份配置只做过静态核对（YAML 可解析、各步骤 shell 通过 `bash -n`、模拟器筛选逻辑用构造的 `simctl` JSON 跑过分支），**未在 Codemagic 上实际跑过**，因此首次真实构建的结果（尤其 Xcode 26 是否就绪、Swift 6 严格并发下的编译错误）仍需以云端日志为准。

M1 验收（真机）：填内网地址 + API Key → 看到 Stash 版本号 → 杀掉 App 重开仍是已登录状态 → 关掉 Wi-Fi 改成外网地址能自动切过去。

M2 验收（真机，逐条对照 Flutter 版）：

1. 列表首屏出现两列卡片，封面、分辨率、时长、字幕角标、演员行齐全；
2. 滚到底自动续页；进详情改完返回，列表停在原位置且内容已更新；
3. 搜索演员名 / 标签名 / 工作室名，结果与 Flutter 版一致，总数不虚高；
4. 筛选面板多选后列表即时刷新，「重置」能清空全部条件；
5. 详情里复制路径、收藏、标记已看 / 重置已看、设默认文件都生效（到 Web UI 复核）；
6. 编辑页只改标题时，抓包确认请求里只有 `title` 一个差异字段；清空日期后服务端真的变空；
7. 多选批量收藏 / 评分 / 标签后，切到 Web UI 复核结果一致；右上角任务按钮能看到进度，连续失败会中止。


## M8 已落地的文件（插值文案 / 批量识别 / 统计 / 链路自愈）

```
ios-native/
├── Core/Support/L10n.swift              # + 插值重载 t(template, language, args) 与模型侧 L10n.current
├── Core/Network/NetHealth.swift         # 链路层失败阈值 2 / 冷却 20s（注入时钟，可单测）
├── Domain/IdentifyModels.swift          # IdentifySource / IdentifyOptions
├── Domain/StatsModels.swift             # LibraryStats（全可选字段）+ StatsFormat
├── Data/StashAPI+Identify.swift         # metadataIdentify / identify，按 introspection 裁剪
├── Data/StashAPI+Stats.swift            # stats 查询（20s 超时）
├── Features/Identify/Identify{Model,View}.swift
├── Features/Stats/Stats{Model,View}.swift
└── Tests/StashAPIIdentifyTests.swift  StatsTests.swift  NetHealthTests.swift
```

M8 与 Flutter 的对照要点：

| 项 | Flutter | 原生 |
|---|---|---|
| 识别来源 | 刮削器 + Stash-box，列表顺序即优先级 | 同；`stash_box_endpoint`（不是单片刮削的 `stash_box_index`） |
| 识别选项 | 封面开、organized 关、跳过多匹配、跳过单名演员 | 同；字段不存在时不下发 |
| 识别范围 | 全部 / 指定文件夹多选（可搜索） | 同；未选来源或未选文件夹都在本地拦截 |
| 统计 | 13 项，分组数 `group_count ?? movie_count` | 同；体积 ≥100 不留小数，时长三档 |
| 自愈 | 连续 2 次链路失败重建 http.Client | 同；重建 URLSession + NetLog 记一条 |

M8 验收（真机，逐条对照 Flutter 版）：

1. 设置 → 媒体库工具 → 批量识别：只勾 Stash-box 提交，抓包确认 `sources` 是 `[{source:{stash_box_endpoint:…}}]`（0.31+）且带 `options`；提交后到「Stash 任务」能看到识别任务；
2. 改成「指定文件夹」但不勾目录点提交，只弹提示、不发请求；勾两个目录后 toast 显示「共 2 个文件夹」，请求里 `paths` 只有这两条；
3. 设置 → 媒体库工具 → 统计：13 张卡片数值与 Web UI / Flutter 版一致；下拉刷新重新取数；杀掉网络后显示「统计查询失败」+ 重试；
4. 断网状态连续触发两次请求（如列表下拉两次），网络日志出现一条「查询链路失败…重建会话丢弃吊死连接」，恢复网络后请求正常；
5. 切换 English / 日本語 后，批量识别、统计、列表批量提示、错误 toast 都跟随语言变化。

## 本轮之后的第一步

M8 收口了最后四块功能缺口（插值文案、批量识别、统计、链路自愈），FEATURE_MAP 里只剩「收藏的演员 / 工作室子页」与 Releases 未开始。接下来：真机跑 M2–M8 验收 → 补剩下的两个页面 → 把 `xcodebuild test` 的第一次报错贴回来。所有 Swift 代码都还没经过编译器，测试也一次没跑过，**没有任何一项可以标「已验证」**。
