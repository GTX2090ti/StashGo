import SwiftUI

/// 主界面：四个入口（短片 / 收藏 / 资料库 / 设置），与 Flutter 的 HomePage 对齐。
///
/// 每个标签各自持有一个 `NavigationStack`，切换标签不丢栈、不丢滚动位置。
struct HomeView: View {
    @Environment(AppContainer.self) private var container
    @Environment(SettingsStore.self) private var settings

    @State private var session: AppSession?

    var body: some View {
        Group {
            if let session {
                // 换档案时整体重建：列表模型持有旧 API，不能复用。
                tabs
                    .environment(session)
                    .id(session.profile.id)
            } else {
                ProgressView()
            }
        }
        // 以「整个档案」为 id：换档案、改地址、改名字都会重建会话，
        // 连带清掉合并搜索缓存与筛选选项缓存（缓存按会话隔离，不串库）。
        .task(id: settings.currentProfile) {
            guard let profile = settings.currentProfile else {
                session = nil
                return
            }
            session = AppSession(container: container, profile: profile)
        }
    }

    private var tabs: some View {
        TabView {
            // 列表页自带 NavigationStack（它有基于 path 的返回刷新逻辑），这里不再套一层。
            SceneListView(mode: .all)
                .tabItem { Label(L10n.t("短片", settings.language), systemImage: "film") }

            SceneListView(mode: .favorites)
                .tabItem { Label(L10n.t("收藏", settings.language), systemImage: "star") }

            // 资料库自带 NavigationStack（四子页共用一条路由），这里不再套一层。
            LibraryView()
                .tabItem {
                    Label(L10n.t("资料库", settings.language), systemImage: "books.vertical")
                }

            NavigationStack {
                SettingsView()
            }
            .tabItem { Label(L10n.t("设置", settings.language), systemImage: "gearshape") }
        }
    }
}
