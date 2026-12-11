import SwiftUI

@main
struct StashGoApp: App {
    @State private var container = AppContainer()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(container)
                .environment(container.settings)
                .preferredColorScheme(container.settings.appearance.colorScheme)
        }
    }
}

/// 根视图：有档案进主界面，没有就登录。M6 会在这里插锁屏拦截。
struct RootView: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Group {
            if settings.hasProfile {
                HomeView()
            } else {
                LoginView()
            }
        }
        .animation(.default, value: settings.currentProfileID)
    }
}
