import SwiftUI

@main
struct StashGoApp: App {
    @State private var container = AppContainer()

    var body: some SwiftUI.Scene {
        WindowGroup {
            RootView()
                .environment(container)
                .environment(container.settings)
        }
    }
}

/// 根视图：有档案进主界面，没有就登录；负责锁屏拦截与后台快照遮挡。
///
/// 生命周期语义与 Flutter 的 `main.dart` 对齐：
/// - `inactive` 就遮住内容（系统在这一阶段拍后台快照），但不重新验证；
/// - 真正进后台时清掉会话解锁标记；
/// - 回前台且开了生物识别锁、本次会话未验证 → 立刻遮挡并弹出锁屏页。
struct RootView: View {
    @Environment(AppContainer.self) private var container
    @Environment(SettingsStore.self) private var settings
    @Environment(\.scenePhase) private var scenePhase

    @State private var showLock = false
    @State private var isObscured = false

    var body: some View {
        Group {
            if settings.hasProfile {
                HomeView()
            } else {
                LoginView()
            }
        }
        .onAppear { container.metrics.markFirstFrame() }
        .animation(.default, value: settings.currentProfileID)
        .overlay {
            // 锁屏页盖在遮挡层之上，所以这里不用判断 showLock：
            // 保留遮挡层才能避免全屏页滑入动画期间露出内容。
            if isObscured {
                ObscureOverlay()
            }
        }
        .fullScreenCover(isPresented: $showLock) {
            LockView(onUnlocked: unlock)
        }
        .task { maybeLock() }
        .onChange(of: scenePhase) { _, phase in
            handle(phase)
        }
        .onChange(of: settings.unlockedThisSession) { _, unlocked in
            // 设置页「立即锁定」会清掉解锁标记，这里立刻补上锁屏。
            if !unlocked, settings.biometricLock, scenePhase == .active {
                maybeLock()
            }
        }
        // 外观与语言都在这里落地：RootView 是 WindowGroup 根视图，
        // 观察 `SettingsStore` 可靠；换语言时 `.id` 重建整棵内容树
        // （与 Flutter 的 `ValueKey('root-…')` 同义），系统控件跟随 locale。
        // `system` 用 `L10n.systemLocale`（与文案同一套解析），不用
        // `Locale.autoupdatingCurrent`——后者是 bundle 解析出的语言。
        .preferredColorScheme(settings.appearance.colorScheme)
        .environment(\.locale, settings.language.locale ?? L10n.systemLocale)
        .id(settings.language)
    }

    // MARK: - 生命周期

    private func handle(_ phase: ScenePhase) {
        switch phase {
        case .inactive:
            isObscured = true
        case .background:
            if settings.biometricLock {
                settings.resetUnlocked()
            }
            isObscured = true
        case .active:
            if settings.biometricLock, !settings.unlockedThisSession {
                maybeLock()
            } else {
                isObscured = false
            }
        @unknown default:
            break
        }
    }

    private func maybeLock() {
        guard settings.biometricLock, !settings.unlockedThisSession, !showLock else { return }
        isObscured = true
        showLock = true
    }

    private func unlock() {
        showLock = false
        isObscured = false
    }
}

/// 后台快照遮挡层：纯色 + 锁形图标，不泄露任何媒体内容。
private struct ObscureOverlay: View {
    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            Image(systemName: "lock.fill")
                .font(.system(size: 38, weight: .regular))
                .foregroundStyle(.tint)
        }
        .accessibilityLabel("已锁定")
    }
}
