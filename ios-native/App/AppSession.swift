import Foundation
import Observation

/// 一次「档案会话」：按当前档案装配 API、合并搜索缓存、筛选选项缓存与批量任务中心。
///
/// 档案切换 / 地址变更时整体重建（`HomeView` 用 `task(id: currentProfileID)` 驱动），
/// 这样任何以「档案 + 地址 + 密钥」为键的缓存都不可能串库——Flutter 版踩过
/// 「设置页每次 rebuild 重发 introspection」「换服务器后搜索缓存串库」两个坑。
@MainActor
@Observable
final class AppSession {
    let profile: ServerProfile
    let api: StashAPI
    let search: SceneSearch
    let filterOptions: FilterOptionsCache
    let batch: BatchTaskCenter
    let log: NetLog

    /// 图片端点用的基址与密钥（相对路径拼接 / 主机名改写都依赖它）。
    let baseURL: String
    let apiKey: String

    init(container: AppContainer, profile: ServerProfile) {
        self.profile = profile
        api = container.api(for: profile)
        search = SceneSearch(api: api)
        filterOptions = FilterOptionsCache()
        batch = container.batch
        log = container.log
        baseURL = profile.imageBaseURL
        apiKey = container.settings.apiKey(for: profile)
    }
}
