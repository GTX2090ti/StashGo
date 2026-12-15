# StashGo

**Stash 媒体库的 iOS 客户端。** Flutter 写的移动端，把翻库、批量整理、刮削、识别、去重和任务监控从浏览器搬进手机。

兼容 **Stash 0.31.x**，要求 **iOS 15+**，构建于 **Flutter 3.50.2 / Dart 3.14**。

[English](README_EN.md) · [更新日志](CHANGELOG.md) · [iOS 构建指南](BUILD_IOS_ZH.md) · [下载](https://github.com/GTX2090ti/StashGo/releases)

---

## 为什么有这个 App

Stash 自带的 Web UI 在手机上只是「能用」：列表一列到底、批量操作没有入口、去重要手动翻、刮削得逐条点。StashGo 把这些高频动作做成手机上顺手的交互：

| 场景 | 在 StashGo 里 |
|---|---|
| 翻库 | 双排横版卡片 + 无限滚动，返回保持原位 |
| 找片 | 标题 / 路径 / 详情 + 演员 + 标签 + 工作室四路并行合并搜索，结果缓存 60 秒 |
| 批量整理 | 多选后批量收藏、评分、打标签、合并、生成封面、设置工作室、加演员 |
| 补元数据 | 三种刮削模式 + Stash-box，多源批量识别 |
| 清重复 | 感知哈希距离 + 时长差查重，多选合并 |
| 隐私 | 缩略图自动打码、面容 / 指纹解锁、API Key 存 Keychain |

## 功能

### 短片

- 双排横版卡片：封面、时长、分辨率、收藏星标、字幕角标（检测到外挂字幕显示「字幕」）
- 无限滚动加载，返回保持进入位置，无翻页按钮
- 排序：添加时间 / 修改时间 / 标题 / 文件大小 / 时长 / 评分 / 工作室等（0.31.1 新枚举）
- 筛选：评分 / 日期 / 时长 / 收藏 / 工作室 / 演员 / 标签（多选 + 带搜索）
- 多选批量：收藏、评分、标签、合并、生成封面、设置工作室、添加演员、全选（选择弹窗均带搜索框）
- 详情页：封面（手动设置优先，完整显示不裁切）、信息、演员 / 工作室 / 标签跳转、编辑、刮削、生成封面、收藏、清除全部刮削、复制文件路径
- 演员标签附拍摄时年龄：有出生日期就显示「名字 · N 岁」（只填到年也算），短片没填日期时按去世 / 当前日期推算
- 文件区：路径单独一行完整显示，附大小 / 时长 / 修改时间；多文件逐块显示，可设为默认文件

### 演员 / 工作室 / 标签

- 卡片列表 + 无限滚动 + 搜索 + 排序；演员 / 工作室竖版卡片（竖屏 3 列）
- 演员详情按「基本信息 / 身体数据 / 职业生涯 / 图像 / 社交 / 档案」分组折叠，收起态显示已填项数；年龄按出生（去世）日期推算
- 编辑与新建共用全字段折叠表单，保存只提交与原值的差异（清空的字段会真的清掉服务端值）
- **演员合并**：详情页入口，搜索多选源演员并入当前演员，解决重名 / 重复
- 工作室详情显示上级 / 子工作室（可跳转）；列表页添加、详情页删除（带确认）
- 标签：全部标签浏览 + 带标签的短片；详情页相关短片

### 刮削

- 三种模式：片段刮削 / 名称刮削 / URL 刮削
- 源：本地刮削器 + Stash-box（StashDB 等）；片段模式自动用本地演员名搜索 box
- 预览：名称 / 别名 / 出生日期 / 国籍 / 三围 / 从业年限 / 标签 + 图片，「应用并写回」置顶
- 演员刮削默认保留原名；写回兼容 0.31.1（`height_cm` / `alias_list` / `performer_input`）
- 标签与已有工作室不覆盖：写回时标签与本地标签取并集（服务端 `tag_ids` 是全量替换语义，合并由客户端完成），已挂工作室时保留原值
- 名字冲突保护：库中已有同名演员时跳过名字写入，其余字段照常保存
- 清除全部刮削（短片详情页）：清空简介 / 日期 / 链接 / 工作室 / 演员 / 标签，标题回填文件名；评分、已看次数与封面不动，需二次确认
- 错误提示中文友好化（404 / 超时 / not implemented / 站点抓取失败）

### 扫描 / 任务 / 生成 / 识别 / 去重

- 扫描：全部或选择二级文件夹，可选生成封面 / 视频预览 / 预览缩略图 / 感知哈希
- 任务队列：实时显示扫描 / 生成 / 清理进度
- 生成封面：详情页单部 / 多选批量 / 任务页全局（0.31.1 `metadataGenerate` + `sceneIDs`）
- 生成选项全量支持：标记图像 / 标记截图 / 转码 / 图片感知哈希 / 图片缩略图 / 片段预览
- **批量识别**：多刮削源按优先级自动匹配短片元数据
- **去重**：按感知哈希距离 + 时长差查找重复，多选合并

### 统计 / 插件

- 统计页：短片 / 图片 / 演员 / 工作室 / 标签等汇总指标
- 插件页：已安装插件列表、启停状态、任务 / 钩子数
- 刮削器包页：已装包列表、按索引源搜索并多选安装、自动补齐依赖、安装进度跟踪、完成后重新加载刮削器

### 服务器与设置

- 多服务器档案（内网 / 外网地址 + API Key，支持路径前缀）+ 工具栏一键切换，按延迟自动选路
- 「测试连接」验证、网络日志、诊断页（档案 / 选路 / 延迟 / Stash 版本）
- 收藏页三子页：短片（已整理）/ 演员（星标）/ 工作室（星标）
- 安全模式：缩略图自动打码，长按临时查看
- 面容解锁：人脸优先，指纹回退（`local_auth`）
- 主题三模式（跟随系统 / 浅色 / 深色）
- 三语界面（简体中文 / English / 日本語），可跟随系统或强制指定

## 安装

Releases 里的 IPA 是**未签名包**，不能直接安装：

1. 用自有开发者证书 + provisioning profile 重签（Xcode、`codesign`，或 Sideloadly 自动签）
2. 用 AltStore / Sideloadly 侧载；有开发环境也可以直接 `flutter install`
3. 免费 Apple ID 签名 7 天过期，过期后重签一次即可

## 构建

Flutter 版本由仓库根的 `.flutter-version` 钉住（当前 `3.50.2`），`pubspec.yaml` 声明 `sdk: ^3.14.0` + `flutter: ">=3.50.2"`。

```bash
flutter pub get
flutter build ios --release --no-codesign
```

Flutter 的未签名 IPA 走 GitHub Actions；Codemagic 现在只跑 iOS 原生版的模拟器编译与单测：

- **GitHub Actions**：`.github/workflows/ios-ipa.yml`，读 `.flutter-version` 安装 SDK，推 `main` 或手动触发，产出未签名 IPA
- **Codemagic**：`codemagic.yaml` 只有一个 `ios-native-simulator` workflow，装 XcodeGen 后对 `ios-native/` 做模拟器构建与 `xcodebuild test`，不签名、不产出 IPA（见 [ios-native/README.md](ios-native/README.md)）

本地构建、真机签名与自签侧载的完整步骤见 [BUILD_IOS_ZH.md](BUILD_IOS_ZH.md)。

## 仓库结构

| 路径 | 内容 |
|---|---|
| `lib/` | 全部 Dart 代码（页面、GraphQL 客户端、任务队列、本地存储） |
| `ios/` | iOS 工程（Runner、Info.plist、AppDelegate） |
| `.flutter-version` | 钉住的 Flutter SDK 版本，本地与 CI 共用 |
| `codemagic.yaml` / `.github/workflows/` | iOS 云端流水线（Codemagic 原生模拟器构建测试；GitHub Actions Flutter IPA） |
| `BUILD_IOS_*.md` | iOS 本地构建与 IPA 打包详解 |
| `ios-native/` | 原生 iOS 实现（SwiftUI / iOS 26）的架构与迁移清单，见 [ios-native/README.md](ios-native/README.md) |
| `CHANGELOG.md` | 逐版本改动记录 |

## 版本与平台

- 版本号：`pubspec.yaml` 的 `version: X.Y.Z+build`（前者 `CFBundleShortVersionString`，后者 `CFBundleVersion`）；关于页显示构建期注入的 `APP_VERSION`。
- Flutter SDK 版本与 App 版本无关，只看 `.flutter-version`。
- 平台历史：v1.6.90 起 iOS 与鸿蒙源码同仓库共用一份 `lib/`；**v1.7.2 起转为 iOS 独享**，`ohos/` 工程、HAP 流水线与 `local_auth_ohos` / `shared_preferences_ohos` 已删除，历史 HAP 仍留在旧版 Release。
- 逐版本改动见 [CHANGELOG.md](CHANGELOG.md)。

## 已知限制

- 只做 iOS，且不含视频播放：看片仍交给 Stash 的 Web UI 或外部播放器。
- 未上架 App Store，只发未签名 IPA。
- `material_ui` / `cupertino_ui` 迁移尚未进行：Flutter 3.50 只是把内置 Material 标记弃用，`flutter/material` 仍可编译。
