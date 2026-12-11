# StashGo for iOS（原生）

`ios-native/` 是 StashGo 的原生 iOS 实现：**SwiftUI + Swift 6，最低 iOS 26，零第三方依赖**，目标是与同仓库的 Flutter 版（`lib/`，21,059 行 Dart）功能对齐，交互按 iOS 原生习惯重做，而不是照搬 Flutter 的控件树。

**当前状态：M1 代码已落地（工程骨架 + GraphQL 数据层 + 登录/多档案/Keychain），待在 Mac 上首次编译验证。** M1 的 Swift 代码在 Linux 上写成，未经过编译器与 Xcode——第一次构建要按下面的步骤跑，遇到报错贴回来即可。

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
| 本地化 | String Catalog（`.xcstrings`） | Flutter 侧 695 条文案、3 种语言 |
| 工程 | XcodeGen（`project.yml`） | 工程文件可审、可 diff，避免 `.xcodeproj` 手改冲突 |
| 测试 | Swift Testing | 数据层用协议注入 mock |

**Bundle ID**：Flutter 版占用 `com.gtx2090ti.stashscrubber`，原生版用 `com.gtx2090ti.stashgo.native`，两版可同时装在手机上做对照。

## 目录规划

```
ios-native/
├── project.yml                  # XcodeGen 工程定义
├── README.md  ARCHITECTURE.md  FEATURE_MAP.md
├── App/                         # App 入口、根路由、依赖装配
├── Core/
│   ├── GraphQL/                 # 请求构造、错误映射、introspection 裁剪
│   ├── Network/                 # NetHealth（内网/外网选路）、日志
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

## M1 已落地的文件

```
ios-native/
├── project.yml                      # XcodeGen：App + StashGoTests 两个 target
├── App/
│   ├── StashGoApp.swift             # @main + RootView（有档案进主界面，否则登录）
│   ├── AppContainer.swift           # 设置/日志/会话装配，按超时缓存 URLSession
│   └── Info.plist                   # 由 XcodeGen 生成，含 ATS、局域网与 FaceID 说明
├── Core/
│   ├── GraphQL/JSONValue.swift      # 变量用的最小 JSON 类型（Sendable）
│   ├── GraphQL/StashError.swift     # 6 类可展示错误，单独识别 401/403
│   ├── GraphQL/GraphQLTransport.swift  # 一次 POST，不含重试
│   ├── Network/NetLog.swift         # 环形日志 200 条，不记 API Key
│   ├── Storage/KeychainStore.swift  # AfterFirstUnlockThisDeviceOnly
│   ├── Storage/SettingsStore.swift  # 档案 JSON + 偏好，同步载入
│   └── Support/URLNormalizer.swift  # 对齐 Flutter normalizeBase
├── Domain/ServerProfile.swift       # 档案、AddrSlot、Appearance
├── Data/StashAPI.swift              # actor：选路 + 换槽重试一次 + version()
├── Features/
│   ├── Login/{LoginModel,LoginView}.swift
│   ├── Home/HomeView.swift          # 连接诊断：版本、当前地址、延迟
│   └── Settings/SettingsView.swift  # 外观、隐私开关、超时、档案、存储状态
└── Tests/                           # Swift Testing：地址、JSON、传输、Keychain、设置
```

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
- 目前没有 `#Preview`：预览会连带编译依赖注入，M1 先保证「零编译风险」优先，M2 补页面时一起加。

M1 验收（真机）：填内网地址 + API Key → 看到 Stash 版本号 → 杀掉 App 重开仍是已登录状态 → 关掉 Wi-Fi 改成外网地址能自动切过去。


## 本轮之后的第一步

M1 只依赖三样东西：GraphQL 端点、档案存储、Keychain。建议先跑通「登录 → 读版本 → 断网重连」，把数据层与选路逻辑验证稳，再往上堆页面——Flutter 版的历史 bug（工作室搜索 422、`count` 虚高、冷启动丢超时设置）都出在这一层，原生实现要在设计阶段就避开，见 ARCHITECTURE 的「要复用的教训」。
