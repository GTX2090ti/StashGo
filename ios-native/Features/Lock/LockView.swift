import SwiftUI

/// 锁屏页：启动或回前台且开启了生物识别锁时全屏覆盖，验证通过后回到主界面。
///
/// 与 Flutter 的 `lock_page.dart` 对齐：
/// - 检测到可用解锁方式后自动拉起系统验证，失败可点按钮重试；
/// - 页面不允许下滑 / 返回退出（`interactiveDismissDisabled`）；
/// - 「无法验证身份？」是解困出口：二次确认后关闭生物识别锁并进入，
///   避免设备没配生物识别时被永久锁在门外。
struct LockView: View {
    /// 验证通过（或用户选择关闭保护）后的回调，由根视图复位遮挡并关页。
    let onUnlocked: () -> Void

    @Environment(SettingsStore.self) private var settings

    private enum Phase: Equatable {
        case checking
        case waiting
        case verifying
        case failed(String)
        case unavailable
    }

    @State private var phase: Phase = .checking
    @State private var showEscapeConfirm = false
    @State private var hasBiometrics = false

    private var language: AppLanguage { settings.language }

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "lock.shield")
                    .accessibilityHidden(true)
                    .font(.system(size: 62, weight: .light))
                    .foregroundStyle(.tint)
                Text("StashGo")
                    .font(.title2.weight(.bold))
                Text(
                    L10n.t(
                        hasBiometrics ? "使用面容或指纹解锁" : "此设备不支持生物识别",
                        language
                    )
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

                Group {
                    switch phase {
                    case .checking, .verifying:
                        ProgressView()
                            .padding(.top, 12)
                    case .waiting, .failed, .unavailable:
                        VStack(spacing: 12) {
                            Button {
                                Task { await authenticate() }
                            } label: {
                                Label(
                                    L10n.t(
                                        hasBiometrics ? "面容 / 指纹解锁" : "无法验证",
                                        language
                                    ),
                                    systemImage: "faceid"
                                )
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!hasBiometrics)
                            .padding(.top, 12)

                            if case .failed(let message) = phase {
                                Text(message)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                            }

                            if case .unavailable = phase {
                                Text(
                                    L10n.t(
                                        "未检测到可用的面容或指纹：请检查系统生物识别设置及本 App 的权限",
                                        language
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)

                                Button(L10n.t("重新检测", language)) {
                                    Task { await prepare() }
                                }
                                .font(.footnote)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)

                Button {
                    showEscapeConfirm = true
                } label: {
                    Text(L10n.t("无法验证？关闭锁屏保护并进入", language))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 36)
        }
        .interactiveDismissDisabled()
        .task { await prepare() }
        .alert(
            L10n.t("无法验证身份？", language),
            isPresented: $showEscapeConfirm
        ) {
            Button(L10n.t("取消", language), role: .cancel) {}
            Button(L10n.t("关闭保护并进入", language), role: .destructive) {
                disableLockAndEnter()
            }
        } message: {
            Text(
                L10n.t(
                    "继续将关闭面容解锁保护并直接进入应用，下次启动不再要求验证。可在「设置 → 隐私」中重新开启。",
                    language
                )
            )
        }
    }

    // MARK: - 流程

    private func prepare() async {
        phase = .checking
        hasBiometrics = BiometricAuthenticator.hasBiometrics()
        guard BiometricAuthenticator.canAuthenticate() else {
            phase = .unavailable
            return
        }
        phase = .waiting
        await authenticate()
    }

    private func authenticate() async {
        phase = .verifying
        do {
            try await BiometricAuthenticator.authenticate(
                reason: L10n.t("验证您的身份以解锁 Stash", language)
            )
            settings.markUnlocked()
            onUnlocked()
        } catch BiometricAuthenticator.Failure.unavailable {
            hasBiometrics = false
            phase = .unavailable
        } catch {
            phase = .failed(L10n.t("验证失败，请重试", language))
        }
    }

    /// 解困出口：先关保护再标记已解锁，否则根视图会继续拦截（顺序与 Flutter 一致）。
    private func disableLockAndEnter() {
        settings.setBiometricLock(false)
        settings.markUnlocked()
        onUnlocked()
    }
}
