# 功能迁移对照表

本文是 Flutter 版（`lib/`）到原生版（`ios-native/`）的逐项对照与进度台账。每完成一项，把「状态」从 `未开始` 改为 `已实现` / `已验证`（真机跑通）。

**口径**：一项功能算「对齐」，是指同一份 Stash 库上，原生版与 Flutter 版显示同样的数据、同样的字段、同样的写回结果；视觉与控件不要求一致（原生版按 iOS 习惯重做）。

## 总量

| 维度 | Flutter 版 | 原生目标 |
|---|---|---|
| 代码 | 21,059 行 Dart（api 2,632 / pages 13,659 / models 912 / widgets 1,395 / settings 565 / l10n 1,549） | 预计 16～22k 行 Swift（估算，按 M1–M7 交付后复尺） |
| 页面 | 39 个 `pages/*.dart` + 5 个 `widgets/*.dart` | `Features/` 下同数量模块 |
| GraphQL | 40 个操作（23 查询 + 17 变更） | 同 40 个操作一一对应，另有 2 个包查询辅助（`InstalledPkgs` / `AvailablePkgs`） |
| 模型 | 17 个类 | `Domain` 17 个 `struct` |
| 文案 | 695 条 × 3 语言 | 758 条（695 迁移 + 63 原生）；`.xcstrings` + `L10n` 双形态 |

## 本轮（M8）进度

**状态口径**：`已实现` = 代码已落地；`已验证` = 真机跑通。当前环境没有 macOS / Xcode，所有条目都停在「已实现（未编译）」，**没有任何一项可标 `已验证`**。

| 类别 | 已实现（未编译） | 仍为未开始 |
|---|---|---|
| 查询 / 变更 | M2–M5 的 23 个查询与 17 个变更 + 任务类操作，以及批量识别（`metadataIdentify`）与 `stats` 查询 | — |
| 页面 | 登录、短片列表（含生成封面）、筛选面板、短片详情 / 编辑、资料库四子页与表单、演员合并、刮削三模式、短片合并、去重、批量识别、统计、Stash 任务、插件、削刮器包、设置、锁屏、诊断、网络日志 | 收藏（演员 / 工作室子页）、Releases |
| 文案 | **758 条**（Flutter 695 条全量 + 原生 63 条）同时以 `L10n` 查表与 `Resources/Localizable.xcstrings` 两种形态存在；页面与模型的插值文案已改走 `L10n.t(template, language, args)`（Core/Data 的兜底错误串除外） | — |
| 无障碍 | 卡片 / 折叠区块 / 信息行 / 日志行 / 任务行 / 统计卡片合并朗读；装饰图标隐藏；多选状态用 selected 特征；打码图有标签 + 双击动作；Toast 主动播报 | 全量 VoiceOver 走查、转子与自定义动作 |
| 性能 | **冷启动拆「首帧 / 首屏」两段打点**，诊断页展示；`network` / `image` / `launch` 三个 signpost 供 Instruments 过滤；已有降采样、LRU、预取、单飞缓存 | 真机 Instruments 剖面与告警阈值 |
| 基础设施 | 错误映射、换槽条件收敛、合并搜索 + 并集 count、筛选选项缓存、批量任务中心、鉴权图片、introspection 裁剪、任务能力探测、包字段裁剪与依赖补齐、安全模式打码、快照遮挡 + 生物锁、**链路失败自愈（阈值 2 / 冷却 20s → 重建会话）** | —（Flutter 没有双侧测速 / 自动选路，不造） |

> 说明：`CreateTag` / `CreateStudio` / `GroupCreate` 属于 P1，但短片编辑页的「新建后直接选中」要用到，M2 提前落地；M3 把 `CreateStudio` / `GroupCreate` 扩展为带 `extra` 字段，供资料库新建表单使用。
>
> 集合没有删除入口：Flutter 版 `group_detail_page.dart` 也只有编辑，因此原生版不实现 `GroupDestroy`，避免两版行为不一致。
>
> M4 的刮削只调用 Stash 的 GraphQL 与外部图片 URL，客户端不实现刮削器；写回沿用 Flutter 语义：空字段不写、标签取并集、短片默认保留本地工作室、演员默认保留本地名字、演员重名时跳过 name。
>
> M5 的任务与包同样只调 Stash 接口：扫描 / 生成 / 清理 / 自动打标签是 GraphQL 变更，任务队列与插件是 GraphQL 查询，客户端不解析媒体文件、不实现削刮器。
>
> M6 的隐私能力全部用系统框架：打码在 `RemoteImage` 渲染层，快照遮挡走 `scenePhase`，生物锁走 `LocalAuthentication`（允许回退系统密码），零第三方依赖。
>
> M7 的文案以 Flutter 表为唯一来源生成，不再手写：`L10n` 与 `.xcstrings` 由同一份数据产出，`L10n.stringCount` 与测试盯住条目数。
>
> M8 收官四块：**批量识别页**（来源顺序、文件夹多选、选项按 introspection 裁剪，15s 超时）、**统计页**（13 张卡片、`group_count ?? movie_count`、体积与时长格式化）、**链路自愈**（`NetHealth` 阈值 2 / 冷却 20s，触发后重建 `URLSession` 并记日志），以及剩余页面的**插值文案**全部改走 `L10n.t`。模型侧新增 `L10n.current`（由 `SettingsStore` 写入）覆盖拿不到 Environment 的 toast / 错误文案。

## 一、GraphQL 操作 → StashAPI

原生版方法名保持与操作名同构，便于对照 Flutter 的 `stash_api.dart`。

### 查询（24）

| 操作 | 原生方法 | 用途 | 优先级 |
|---|---|---|---|
| `FindScenes` | `findScenes(filter:sort:)` | 短片列表 / 搜索 | P0 |
| `FindScene` | `scene(id:)` | 短片详情 | P0 |
| `SearchIds` | `sceneIDs(page:perPage:q:sort:direction:sceneFilter:)` | 「只查 id」算精确 count | P0 |
| `FindPerformers` | `findPerformers(...)` | 演员列表 | P1 |
| `FindPerformer` | `performer(id:)` | 演员详情（全字段 + 折叠分组） | P1 |
| `FindStudios` | `findStudios(...)` | 工作室列表 | P1 |
| `FindStudio` | `studio(id:)` | 工作室详情（上级 / 子工作室） | P1 |
| `FindStudioByName` | `findStudiosByName(_:)` | 写回时按名复用，避免重名新建 | P1 |
| `FindTags` | `findTagsPaged(...)` | 标签列表（分页 + 搜索） | P1 |
| `FindTag` | `tag(id:)` | 标签详情 + 相关短片 | P1 |
| `FindTagByName` | `findTagsByName(_:)` | 写回时按名复用 | P1 |
| `FindGroups` | `findGroups(...)` | 集合列表 | P1 |
| `FindGroup` | `group(id:)` | 集合详情 | P1 |
| `SceneGroups` | `sceneGroups(sceneIDs:)` | 短片所属集合 | P1 |
| `FindDuplicateScenes` | `findDuplicateScenes(distance:durationDiff:)` | 去重（phash 距离 + 时长差） | P1 |
| `ScrapeSingleScene` | `scrapeSceneFragment(source:sceneID:)` / `scrapeSceneByName(source:term:)` | 短片片段 / 名称刮削 | P1 |
| `ScrapeSceneURL` | `scrapeSceneURL(_:)` | 短片 URL 刮削 | P1 |
| `ScrapeSinglePerformer` | `scrapePerformerFragment(source:performerInput:)` / `scrapePerformerByName(source:term:)` | 演员片段 / 名称刮削 | P1 |
| `ScrapePerformerURL` | `scrapePerformerURL(_:)` | 演员 URL 刮削 | P1 |
| `ScrapeSingleStudio` | `scrapeStudioByName(source:term:)` | 工作室按名称刮削（Stash-box） | P1 |
| `ListScrapers` | `scrapers(kind:)` + `stashBoxes()` | 已装刮削器 + Stash-box 列表 | P1 |
| `InstalledPkgs` | `installedPackages()` | 刮削器包：已装 | P2 |
| `AvailablePkgs` | `availablePackages(source:)` | 刮削器包：索引可装 | P2 |
| `Stats` | `stats()` | 媒体库统计（M8） | P1 |

### 变更（18）

| 操作 | 原生方法 | 用途 | 优先级 |
|---|---|---|---|
| `UpdateScene` | `updateScene(id:fields:)` | 短片编辑（只提交差异） | P0 |
| `BulkSceneUpdate` | `bulkUpdateScenes(ids:fields:)` | 批量收藏 / 评分 / 标签 / 工作室 / 演员（每 100 个分块） | P0 |
| `SceneAddPlay` | `addPlay(sceneID:)` | 标记已看 | P0 |
| `SceneResetPlayCount` | `resetPlays(sceneID:)` | 清零已看次数 | P0 |
| `SceneMerge` | `mergeScenes(sources:destination:)` | 合并短片（播放 / O 记录一并合并） | P1 |
| `DestroyScene` | `deleteScene(id:deleteFile:deleteGenerated:)` | 删除短片（默认不动磁盘文件） | P1 |
| `CreatePerformer` | `createPerformer(fields:)` | 新建演员 | P1 |
| `UpdatePerformer` | `updatePerformer(id:fields:)` | 演员编辑 | P1 |
| `DestroyPerformer` | `deletePerformer(id:)` | 删除演员 | P1 |
| `PerformerMerge` | `mergePerformers(sources:destination:)` | 演员合并 | P1 |
| `CreateStudio` | `createStudio(name:extra:)` | 新建工作室 | P1 |
| `UpdateStudio` | `updateStudio(id:fields:)` | 工作室编辑 | P1 |
| `DestroyStudio` | `deleteStudio(id:)` | 删除工作室 | P1 |
| `CreateTag` | `createTag(name:)` | 新建标签 | P1 |
| `GroupCreate` | `createGroup(name:extra:)` | 新建集合 | P1 |
| `GroupUpdate` | `updateGroup(id:fields:)` | 集合编辑（增删短片） | P1 |
| `InstallPkgs` | `installPackages(_:)` | 安装刮削器包（异步任务，轮询 job） | P2 |
| `Identify` / `MetadataIdentify` | `identifyScenes(sources:options:sceneIDs:paths:)` | 批量识别（M8，15s 超时） | P1 |

> **规格修正（M5）**：旧文档写「另有 8 个非 GraphQL 的 REST 辅助」。实际情况是 **10 个** GraphQL 操作，Stash 没有对应的 REST 接口：`version`（query）、`metadataScan` / `generate` / `clean` / `autoTag` / `installPackages` / `reloadScrapers`（mutation）、`jobQueue` / `plugins` / `configuration`（query）。原生版一律走 `StashAPI.request` 的 GraphQL POST，只有任务结果是按 job id 轮询 `jobQueue`。`identifyScenes` 已在 M8 落地（`Data/StashAPI+Identify.swift`），并按 introspection 裁剪 mutation 名、来源包装、options 与 `paths`。
>
> 落地位置：`Data/StashAPI+Tasks.swift`（扫描 / 生成 / 清理 / 打标签 / 任务队列 / 媒体库路径）、`Data/StashAPI+Packages.swift`（插件 / 包源 / 已装 / 可装 / 安装 / 重载）、`Data/StashAPI+Identify.swift`（批量识别）、`Data/StashAPI+Stats.swift`（统计）。

## 二、模型 → Swift 类型

| Flutter | Swift | 备注 |
|---|---|---|
| `Scene` | `struct Scene` | 含 `paths`、`files`、`performers`、`tags`、`studio`、`groups` |
| `ScenePaths` / `SceneFile` | `struct ScenePaths` / `SceneFile` | 多文件、默认文件 |
| `Performer` | `struct Performer` | 0.31.1 全字段（身高 / 三围 / alias_list / 生涯起止等） |
| `Studio` | `struct Studio` | 含 `parent` / `child_studios` |
| `Tag` | `struct Tag` | |
| `Group` | `struct Group` | 集合 |
| `FindResult<T>` | `struct FindResult<Item>` | `count` + `items`，count 必须是精确并集 |
| `SceneFilterState` | `struct SceneFilter` | 筛选条件（评分 / 日期 / 时长 / 收藏 / 工作室 / 演员 / 标签） |
| `Scraper` | `struct Scraper` | 本地刮削器与 box |
| `StashBoxInfo` | `struct StashBox` | |
| `ScrapedScene` / `ScrapedPerformer` / `ScrapedStudio` / `ScrapedTag` | 同名 `struct` | 刮削候选，字段全可选 |
| `ScraperPkg` / `PackageSource` | `struct ScraperPackage` / `PackageSource` | 参数化包类型；`requires` 兼容字符串与对象两种形状 |
| （Flutter 用 Map） | `struct Job` | 任务队列：`id/status/description/progress/error/subTasks`，子任务兼容字符串 |
| （Flutter 用 Map） | `struct StashPlugin` / `PluginSetting` | 插件：任务 / 钩子 / 设置项 |
| （Flutter 用 Map） | `struct TaskCapabilities` | Mutation 字段集合 + `ScanMetadataInput` 字段，决定开关与 mutation 名 |

约定：**服务端字段一律 `Optional`**，解码失败不整页崩（Flutter 版靠 introspection 裁剪规避，原生版两层保险：可选 + 裁剪）。

## 三、页面 → Features 模块

| Flutter 文件 | 原生模块 | 作用 | 优先级 |
|---|---|---|---|
| `main.dart` | `App/StashGoApp` | 根视图、主题、语言、锁屏拦截 | P0 |
| `home_page.dart` | `App/HomeTabs` | 四标签：短片 / 收藏 / 资料库 / 设置 | P0 |
| `login_page.dart` | `Features/Login` | 地址 + API Key 登录、测试连接 | P0 |
| `scene_list_page.dart` | `Features/SceneList` | 双排横版卡片、无限滚动、多选批量 | P0 |
| `scene_filter_sheet.dart` | `Features/SceneList/FilterSheet` | 筛选面板（多选 + 搜索） | P0 |
| `scene_detail_page.dart` | `Features/SceneDetail` | 封面、信息、文件区、操作入口；工作室 / 演员 / 标签点进对应详情 | P0 |
| `scene_edit_page.dart` | `Features/SceneEdit` | 编辑（只提交差异） | P0 |
| `settings_page.dart` | `Features/Settings` | 外观 / 语言 / 安全模式 / 生物锁 / 关于 | P0 |
| `server_settings_page.dart` | `Features/Settings/Server` | 多档案、内网 / 外网地址、测试连接 | P0 |
| `adaptive_grid.dart` | `Core/Support/AdaptiveGrid` | 自适应列数 | P0 |
| `favorites_page.dart` | `Features/Favorites` | 三子页：短片 / 演员 / 工作室 | P1 |
| `library_page.dart` | `Features/Library` | 资料库四子页：标签 / 演员 / 工作室 / 集合 | P1 |
| `tags_page.dart` | `Features/Library/TagListView` | 标签浏览 | P1 |
| `tag_detail_page.dart` | `Features/Library/TagDetailView` | 标签详情 + 相关短片 | P1 |
| `performer_list_page.dart` | `Features/Library/PerformerListView` | 演员列表 | P1 |
| `performer_detail_page.dart` | `Features/Library/PerformerDetailView` | 六组折叠表单展示 | P1 |
| `performer_edit_page.dart` | `Features/Library/PerformerEditView` | 编辑 | P1 |
| `performer_create_page.dart` | `Features/Library/PerformerEditView`（新建） | 新建 | P1 |
| `performer_form.dart` | `Features/Library/PerformerEditView` + `Domain/PerformerDraft` | 编辑与新建共用表单 | P1 |
| `performer_merge_page.dart` | `Features/Library/PerformerMergeView` | 多选源演员并入 | P1 |
| `studio_list_page.dart` | `Features/Library/StudioListView` | 工作室列表 | P1 |
| `studio_detail_page.dart` | `Features/Library/StudioDetailView` | 上级 / 子工作室、相关短片 | P1 |
| `studio_edit_page.dart` | `Features/Library/StudioEditView` | 编辑 | P1 |
| `studio_create_page.dart` | `Features/Library/StudioEditView`（新建） | 新建 | P1 |
| `studio_form.dart` | `Features/Library/StudioEditView` + `Domain/StudioDraft` | 共用表单 | P1 |
| `groups_page.dart` | `Features/Library/GroupListView` | 集合列表（名称 / 日期 / 短片数 / 评分排序） | P1 |
| `group_detail_page.dart` | `Features/Library/GroupDetailView` | 集合详情 | P1 |
| `group_create_page.dart` | `Features/Library/GroupEditView` + `Domain/GroupDraft` | 新建集合（全字段） | P1 |
| `scrape_page.dart` | `Features/Scrape` | 三模式刮削、预览、写回 | P1 |
| `identify_page.dart` | `Features/Identify` | 批量识别（源 + 文件夹多选） | P1（M8 已实现） |
| `merge_page.dart` | `Features/SceneDetail/SceneMergeView` | 搜索并合并短片 | P1 |
| `duplicate_page.dart` | `Features/Duplicates` | 去重列表 + 多选合并 | P1 |
| `stats_page.dart` | `Features/Stats` | 媒体库汇总指标 | P1（M8 已实现） |
| `stash_tasks_page.dart` | `Features/Tasks` | 扫描 / 生成 / 清理任务进度 | P2 |
| `plugins_page.dart` | `Features/Plugins` | 插件列表、启停、任务数 | P2 |
| `scraper_packages_page.dart` | `Features/ScraperPackages` | 包列表 / 搜索安装 / 进度 | P2 |
| `diagnostics_page.dart` | `Features/Diagnostics` | 档案 / 选路 / 延迟 / 版本 | P2 |
| `net_log_page.dart` | `Features/NetLog` | 请求日志（脱敏） | P2 |
| `releases_page.dart` | `Features/Releases` | 拉 GitHub Releases 列表 | P2 |
| `lock_page.dart` | `Features/Lock` | 生物锁 / 手动锁 / 失败出口 | P1（M6） |

## 四、基础设施与组件

| Flutter | 原生 | 说明 | 优先级 |
|---|---|---|---|
| `api/stash_api.dart`（2,632 行含 4 文件） | `Data/StashAPI` + `Core/GraphQL` | 请求构造、字段裁剪、错误映射 | P0 |
| `api/filter_options_cache.dart` | `Data/FilterOptionsCache` | 筛选选项单次拉取 + 缓存 | P0 |
| `api/net_health.dart` | `Core/Network/NetHealth` + `StashAPI` | 链路层失败阈值 2 / 冷却 20s → 重建 `URLSession`；换槽重试在 `StashAPI.request` | P0（M8 已实现） |
| `api/net_log.dart` | `Core/Network/NetLog` + `Features/NetLog` | 环形日志（500 条，脱敏）+ 页面导出 / 清空 | P2 |
| `settings/app_settings.dart` | `Core/Storage/SettingsStore` | 档案、外观、**语言**、安全模式、生物锁、会话解锁标记、槽位 | P0 |
| `settings/secure_store.dart` | `Core/Storage/Keychain` | API Key 存储 + 降级标记 | P0 |
| `tasks/batch_task_center.dart` | `Data/BatchTaskCenter` | 串行队列 + 每 100 个 id 一块 / 逐条操作 4 路并发 + 连续 3 块失败中止 | P0 |
| `widgets/common.dart`（9 个组件） | `Features/Shared/*` | `AuthImage`→`RemoteImage`、`SectionTitle`/`FoldSection`/`InfoRow`/`StatusView` 等 | P0 |
| `widgets/batch_task_button.dart` | 工具栏任务按钮 | 进度 / 取消 / 清理 | P0 |
| `widgets/server_switcher.dart` / `slot_badge.dart` | 工具栏档案切换 + 槽位徽标 | 显示当前内 / 外网与延迟 | P0 |
| `widgets/zh_toolbar.dart` | — | **不迁移**：当初为鸿蒙系统粘贴菜单失效而自绘，iOS 用系统文本选择菜单 | — |
| `l10n/*.dart`（695 条 × 3） | `Resources/Localizable.xcstrings` + `Core/Support/L10n`（758 条，同一份数据） | 695 条全量导入 + 63 条原生；未收录回落中文；插值文案已全部改走 `L10n.t` | P0 起 |

## 五、明确的取舍

| 项 | 决定 | 理由 |
|---|---|---|
| 视频播放 | 不做 | Flutter 版也没有播放器，看片走 Web UI / 外部播放器 |
| 自绘 Material 视觉 | 不做 | 原生版用系统控件 + Liquid Glass 材质；`Card`/`Chip` 的阴影与圆角体系不照搬 |
| `zh_toolbar` 自绘选择菜单 | 不做 | 系统文案菜单可用，自绘属于鸿蒙遗留 |
| —（Flutter 无对应） | `Core/Support/PerformanceMetrics` | `LaunchMetrics` 首帧 / 首屏 + network / image / launch signpost | P2 |
| —（Flutter 无对应） | 无障碍语义 | 卡片 / 折叠 / 信息行合并朗读、装饰图标隐藏、打码图动作、Toast 播报 | P2 |
| 鸿蒙相关分支 | 不做 | Flutter 侧已于 v1.7.2 移除 |
| SwiftData | 不用 | 档案只有几个、偏好十几项，JSON + `UserDefaults` 更可控 |
| 第三方依赖 | 不引 | 图片缓存、GraphQL、Keychain 都用系统框架自建，编译风险最低 |
| 主题自定义色 | 保留 | Flutter 版有三模式主题；原生版用 `.preferredColorScheme` + 少量语义色，不搞完整调色板 |

## 六、P0 验收清单

> 以下全部**待真机执行**：项目里的 Swift 代码尚未在 Xcode 下编译过，任何一项都还没有验证结论。

逐条在真机上对照 Flutter 版，全部通过才算 M2 完成。

- [ ] 输入内网地址 + API Key 能登录，错误密钥给出可读提示而不是原文报错
- [ ] 内网 / 外网两地址都填时，断开 Wi-Fi 能自动切到外网（诊断页能看到切换原因与新延迟）
- [ ] 短片列表首屏 60 条可见封面，滚动到底自动加载下一页，返回列表保持原位置
- [ ] 合并搜索（标题 + 演员 + 标签 + 工作室）结果与 Flutter 版一致，页码总数与 Flutter 版相同
- [ ] 筛选面板多选后列表即时刷新，筛选条件可清空
- [ ] 详情页封面不裁切，文件区路径可复制，多文件能设默认
- [ ] 短片详情的工作室 / 演员 / 标签点进对应详情；演员 / 工作室详情里的编辑 / 合并等二级入口仍可继续深入
- [ ] 编辑只提交改动字段；清空某字段后服务端真的变空
- [ ] 多选批量收藏 / 评分 / 标签后，切到 Web UI 复核结果一致
- [ ] 背景切到多任务界面时看不到缩略图内容（安全模式开启时）
- [ ] 冷启动后网络超时设置仍是用户设定值（不是默认 10s/15s）

## 七、M4 验收清单

> 同样**待真机执行**：本轮新增的刮削 / 去重代码未在 Xcode 下编译过。

- [ ] 演员详情点「削刮」：片段模式能列出本地刮削器，名称模式能列出 Stash-box 与本地刮削器，URL 模式能提交链接；
- [ ] 工作室详情点「削刮」：只走 Stash-box 名称匹配，结果可预览并写回链接 / 图片；
- [ ] 短片详情点「削刮」：片段 / 名称 / URL 三模式均返回候选，预览字段与 Flutter 版一致；
- [ ] 写回短片后到 Web UI 复核：空字段未被清空，已有工作室保留，标签是并集，演员按名复用；
- [ ] 写回演员后复核：本地名字未被覆盖，别名拆成 `alias_list`，身高 / 体重 / 从业年限写入正确；
- [ ] 演员刮削结果与库中另一演员同名时，只写其余字段并提示「名字冲突未写入」；
- [ ] 短片详情「合并短片」：搜索并多选源短片，合并后源条目消失、文件与播放记录归并到目标；
- [ ] 设置 → 媒体库工具 → 去重：距离 / 时长差可切换，能查出重复组并选保留项；
- [ ] 去重合并后重新搜索，组内只剩保留项；删除只影响库记录，磁盘文件仍在；
- [ ] 刮削失败（404 / not implemented / 超时）显示可读中文提示，而不是原始报错。
