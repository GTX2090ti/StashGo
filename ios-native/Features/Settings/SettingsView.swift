import SwiftUI

/// 设置：外观、语言、隐私（安全模式 / 生物识别锁）、网络、档案、工具、诊断、关于。
///
/// M6 起三语切换即时生效（`.id(语言)` 重建 + `L10n` 查表），安全模式与生物锁
/// 都接系统能力：图片打码走 `RemoteImage`，验证走 `LocalAuthentication`。
struct SettingsView: View {
    @Environment(SettingsStore.self) private var settings

    @State private var showLanguage = false

    private var language: AppLanguage { settings.language }
    private var biometricsAvailable: Bool { BiometricAuthenticator.hasBiometrics() }

    var body: some View {
        Form {
            Section {
                Picker(L10n.t("主题", language), selection: Binding(
                    get: { settings.appearance },
                    set: { settings.setAppearance($0) }
                )) {
                    ForEach(Appearance.allCases) { option in
                        Text(L10n.t(option.label, language)).tag(option)
                    }
                }
                .pickerStyle(.segmented)

                Button {
                    showLanguage = true
                } label: {
                    HStack {
                        Text(L10n.t("语言", language))
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(L10n.languageName(settings.language, preference: settings.language))
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .accessibilityHidden(true)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            } header: {
                Text(L10n.t("外观", language))
            } footer: {
                Text(L10n.t("语言切换立即生效；未收录的文案暂时保留中文。", language))
            }

            Section {
                Toggle(L10n.t("安全模式", language), isOn: Binding(
                    get: { settings.safeMode },
                    set: { settings.setSafeMode($0) }
                ))
                Text(L10n.t("缩略图打码，长按可临时查看", language))
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                Toggle(L10n.t("生物识别锁", language), isOn: Binding(
                    get: { settings.biometricLock },
                    set: { settings.setBiometricLock($0) }
                ))
                .disabled(!biometricsAvailable && !settings.biometricLock)
                Text(
                    L10n.t(
                        biometricsAvailable
                            ? "启动 App 与回到前台时需 Face ID / 指纹验证"
                            : "此设备不支持生物识别",
                        language
                    )
                )
                .font(.footnote)
                .foregroundStyle(.secondary)

                if settings.biometricLock {
                    Button(L10n.t("立即锁定", language)) {
                        settings.resetUnlocked()
                    }
                }
            } header: {
                Text(L10n.t("隐私", language))
            } footer: {
                if settings.biometricLock {
                    Text(L10n.t("立即锁定会清掉本次会话的解锁状态，回到前台需要重新验证。", language))
                }
            }

            Section {
                Stepper(
                    "\(L10n.t("请求超时", language)) \(Int(settings.requestTimeout))\(unit)",
                    value: Binding(
                        get: { Int(settings.requestTimeout) },
                        set: { settings.setTimeout(request: TimeInterval($0), resource: nil) }
                    ),
                    in: 5...30
                )
                Stepper(
                    "\(L10n.t("整体超时", language)) \(Int(settings.resourceTimeout))\(unit)",
                    value: Binding(
                        get: { Int(settings.resourceTimeout) },
                        set: { settings.setTimeout(request: nil, resource: TimeInterval($0)) }
                    ),
                    in: 10...120,
                    step: 5
                )
            } header: {
                Text(L10n.t("网络", language))
            } footer: {
                Text(L10n.t("这两个值在启动时载入，冷启动不会回落到默认值。", language))
            }

            Section {
                ForEach(settings.profiles) { profile in
                    Button {
                        settings.selectProfile(profile.id)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(profile.name)
                                    .foregroundStyle(.primary)
                                Text(
                                    profile.lanURL.isEmpty
                                        ? L10n.t("未填写内网地址", language)
                                        : URLNormalizer.displayHost(profile.lanURL)
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if profile.id == settings.currentProfileID {
                                Image(systemName: "checkmark")
                                    .accessibilityHidden(true)
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
                .onDelete { indexSet in
                    let ids = indexSet.map { settings.profiles[$0].id }
                    for id in ids {
                        settings.deleteProfile(id)
                    }
                }
            } header: {
                Text(L10n.t("服务器档案", language))
            } footer: {
                Text(L10n.t("左滑删除会同时清掉该档案在钥匙串里的 API Key。", language))
            }

            Section {
                NavigationLink(L10n.t("Stash 任务", language)) {
                    TasksView()
                }
                NavigationLink(L10n.t("插件", language)) {
                    PluginsView()
                }
                NavigationLink(L10n.t("削刮器包", language)) {
                    ScraperPackagesView()
                }
            } header: {
                Text(L10n.t("Stash 服务端", language))
            } footer: {
                Text(L10n.t("扫描 / 生成 / 清理任务与进度、已安装插件、削刮器包的查看与安装。安装包后会自动重载削刮器，不必重启容器。", language))
            }

            Section {
                NavigationLink(L10n.t("重复短片去重", language)) {
                    DuplicatesView()
                }
                NavigationLink(L10n.t("批量识别", language)) {
                    IdentifyView()
                }
                NavigationLink(L10n.t("统计", language)) {
                    StatsView()
                }
            } header: {
                Text(L10n.t("媒体库工具", language))
            } footer: {
                Text(L10n.t("按 phash 距离与时长差查找疑似重复短片，组内保留一个并合并其余；合并后源条目从库中移除。", language))
            }

            Section {
                NavigationLink(L10n.t("连接诊断", language)) {
                    DiagnosticsView()
                }
                NavigationLink(L10n.t("网络日志", language)) {
                    NetLogView()
                }
            } header: {
                Text(L10n.t("排查", language))
            } footer: {
                Text(L10n.t("诊断看版本 / 地址 / 延迟；日志记录每次请求的状态与耗时（不含 API Key）。", language))
            }

            if !settings.storageAvailable {
                Section {
                    Label(L10n.t("本地存储不可用", language), systemImage: "exclamationmark.shield.fill")
                        .foregroundStyle(.orange)
                } footer: {
                    Text(L10n.t("档案文件或钥匙串写入失败，API Key 可能未安全保存。功能可用，但建议检查设备是否设置了锁屏密码。", language))
                }
            }

            Section(header: Text(L10n.t("关于", language))) {
                LabeledContent(L10n.t("版本", language), value: Self.appVersion)
                LabeledContent(L10n.t("构建", language), value: Self.buildNumber)
                LabeledContent("Flutter 版对照", value: "1.7.2+704")
            }
        }
        .navigationTitle(L10n.t("设置", language))
        .sheet(isPresented: $showLanguage) {
            languageSheet
        }
    }

    // MARK: - 语言选择

    private var languageSheet: some View {
        NavigationStack {
            List {
                ForEach(AppLanguage.allCases) { option in
                    Button {
                        showLanguage = false
                        settings.setLanguage(option)
                    } label: {
                        HStack {
                            Text(L10n.languageName(option, preference: language))
                                .foregroundStyle(.primary)
                            Spacer()
                            if option == settings.language {
                                Image(systemName: "checkmark")
                                    .accessibilityHidden(true)
                                    .foregroundStyle(.tint)
                            }
                        }
                    }
                }
            }
            .navigationTitle(L10n.t("语言", language))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.t("完成", language)) { showLanguage = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    /// 超时单位：中文 / 日文用「秒」，英文用 s。
    private var unit: String {
        L10n.effectiveCode(language) == "en" ? "s" : "秒"
    }

    private static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private static var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
    }
}
