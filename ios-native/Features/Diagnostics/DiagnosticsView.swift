import SwiftUI

/// 连接诊断：档案、生效地址、延迟、选路原因、Stash 版本、会话与存储。
///
/// 与 Flutter 的 `diagnostics_page.dart` 同字段口径；Flutter 没有「两侧独立测速」，
/// 这里只显示当前生效地址的实测往返延迟。
struct DiagnosticsView: View {
    @Environment(AppContainer.self) private var container
    @Environment(SettingsStore.self) private var settings

    @State private var version: String?
    @State private var state: StashAPI.State?
    @State private var errorMessage: String?
    @State private var isLoading = false

    private var language: AppLanguage { settings.language }

    var body: some View {
        List {
            SwiftUI.Section(header: Text(L10n.t("当前档案", language))) {
                if let profile = settings.currentProfile {
                    LabeledContent(L10n.t("档案", language), value: profile.name)
                    LabeledContent(
                        L10n.t("生效地址", language),
                        value: state?.activeSlot.label ?? profile.preferredSlot.label
                    )
                    LabeledContent(
                        L10n.t("生效 URL", language),
                        value: profile.imageBaseURL.isEmpty
                            ? L10n.t("（未配置）", language)
                            : profile.imageBaseURL
                    )
                    LabeledContent(
                        L10n.t("选路结论", language),
                        value: settings.lastSwitchReason.isEmpty ? "—" : settings.lastSwitchReason
                    )
                } else {
                    Text(L10n.t("没有选中档案", language)).foregroundStyle(.secondary)
                }
            }

            SwiftUI.Section(header: Text(L10n.t("连接状态", language)), footer: SwiftUI.Group {
                if !settings.lastSwitchReason.isEmpty {
                    Text(settings.lastSwitchReason)
                }
            }) {
                if isLoading {
                    HStack {
                        ProgressView()
                        Text(L10n.t("正在读取版本…", language))
                            .foregroundStyle(.secondary)
                    }
                } else if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                } else if let version {
                    LabeledContent(L10n.t("Stash 版本", language), value: version)
                    if let state {
                        LabeledContent(
                            L10n.t("内网地址", language),
                            value: latencyText(state.latencyMs[.lan])
                        )
                        LabeledContent(
                            L10n.t("外网地址", language),
                            value: latencyText(state.latencyMs[.wan])
                        )
                        if state.consecutiveFailures > 0 {
                            LabeledContent(
                                L10n.t("连续失败", language),
                                value: "\(state.consecutiveFailures)"
                            )
                            .foregroundStyle(.orange)
                        }
                    }
                } else {
                    Text(L10n.t("尚未连接", language)).foregroundStyle(.secondary)
                }

                Button(L10n.t("重新诊断", language)) {
                    Task { await refresh() }
                }
                .disabled(isLoading)
            }

            SwiftUI.Section(header: Text(L10n.t("登录与会话", language))) {
                LabeledContent(
                    L10n.t("钥匙串", language),
                    value: settings.storageAvailable
                        ? L10n.t("可用", language)
                        : L10n.t("不可用（已降级）", language)
                )
                LabeledContent(
                    L10n.t("请求超时", language),
                    value: "\(Int(settings.requestTimeout))\(unit)"
                )
                LabeledContent(
                    L10n.t("整体超时", language),
                    value: "\(Int(settings.resourceTimeout))\(unit)"
                )
            }

            SwiftUI.Section {
                LabeledContent(
                    L10n.t("启动到首帧", language),
                    value: Self.milliseconds(container.metrics.firstFrameMilliseconds)
                )
                LabeledContent(
                    L10n.t("首屏数据", language),
                    value: Self.milliseconds(container.metrics.firstPageMilliseconds)
                )
            } header: {
                Text(L10n.t("性能", language))
            } footer: {
                Text(L10n.t("冷启动目标：内网 ≤ 1.5s 到首屏", language))
            }
        }
        .navigationTitle(L10n.t("诊断", language))
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
        .refreshable { await refresh() }
    }

    private var unit: String {
        L10n.effectiveCode(language) == "en" ? "s" : "秒"
    }

    private func latencyText(_ milliseconds: Int?) -> String {
        guard let milliseconds, milliseconds > 0 else {
            return L10n.t("未配置", language)
        }
        return "\(milliseconds) ms"
    }

    /// 没有打点（例如还没进过列表）时显示「未检测」。
    private static func milliseconds(_ value: Int?) -> String {
        guard let value else { return "—" }
        return "\(value) ms"
    }

    private func refresh() async {
        guard let profile = settings.currentProfile else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let api = container.api(for: profile)
        do {
            let fetched = try await api.version()
            let snapshot = await api.state()
            version = fetched
            state = snapshot
            settings.noteSwitch(
                reason: L10n.t("{slot} 直连", language, ["slot": snapshot.activeSlot.label]),
                latencyMs: snapshot.latencyMs[snapshot.activeSlot] ?? -1
            )
        } catch {
            version = nil
            state = nil
            errorMessage = (error as? StashError)?.errorDescription ?? error.localizedDescription
        }
    }
}
