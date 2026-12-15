import SwiftUI

/// 设置：外观、隐私、网络、档案、诊断入口、关于。
/// 安全模式的实际打码与锁屏拦截在 M6 生效，这里先把开关与持久化打通。
struct SettingsView: View {
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        Form {
            Section("外观") {
                Picker("主题", selection: Binding(
                    get: { settings.appearance },
                    set: { settings.setAppearance($0) }
                )) {
                    ForEach(Appearance.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Toggle("安全模式", isOn: Binding(
                    get: { settings.safeMode },
                    set: { settings.setSafeMode($0) }
                ))
                Toggle("生物识别锁", isOn: Binding(
                    get: { settings.biometricLock },
                    set: { settings.setBiometricLock($0) }
                ))
            } header: {
                Text("隐私")
            } footer: {
                Text("开关会立即持久化；打码与锁屏拦截至 M6 生效，届时同一份设置直接接管。")
            }

            Section {
                Stepper(
                    "请求超时 \(Int(settings.requestTimeout)) 秒",
                    value: Binding(
                        get: { Int(settings.requestTimeout) },
                        set: { settings.setTimeout(request: TimeInterval($0), resource: nil) }
                    ),
                    in: 5...30
                )
                Stepper(
                    "整体超时 \(Int(settings.resourceTimeout)) 秒",
                    value: Binding(
                        get: { Int(settings.resourceTimeout) },
                        set: { settings.setTimeout(request: nil, resource: TimeInterval($0)) }
                    ),
                    in: 10...120,
                    step: 5
                )
            } header: {
                Text("网络")
            } footer: {
                Text("这两个值在启动时载入，冷启动不会回落到默认值。")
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
                                        ? "未填写内网地址"
                                        : URLNormalizer.displayHost(profile.lanURL)
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if profile.id == settings.currentProfileID {
                                Image(systemName: "checkmark")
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
                Text("服务器档案")
            } footer: {
                Text("左滑删除会同时清掉该档案在钥匙串里的 API Key。")
            }

            Section {
                NavigationLink("Stash 任务") {
                    TasksView()
                }
                NavigationLink("插件") {
                    PluginsView()
                }
                NavigationLink("削刮器包") {
                    ScraperPackagesView()
                }
            } header: {
                Text("Stash 服务端")
            } footer: {
                Text("扫描 / 生成 / 清理任务与进度、已安装插件、削刮器包的查看与安装。安装包后会自动重载削刮器，不必重启容器。")
            }

            Section {
                NavigationLink("重复短片去重") {
                    DuplicatesView()
                }
            } header: {
                Text("媒体库工具")
            } footer: {
                Text("按 phash 距离与时长差查找疑似重复短片，组内保留一个并合并其余；合并后源条目从库中移除。")
            }

            Section {
                NavigationLink("连接诊断") {
                    DiagnosticsView()
                }
            } header: {
                Text("排查")
            } footer: {
                Text("查看 Stash 版本、当前生效地址、往返延迟与上次选路原因。")
            }

            if !settings.storageAvailable {
                Section {
                    Label("本地存储不可用", systemImage: "exclamationmark.shield.fill")
                        .foregroundStyle(.orange)
                } footer: {
                    Text("档案文件或钥匙串写入失败，API Key 可能未安全保存。功能可用，但建议检查设备是否设置了锁屏密码。")
                }
            }

            Section("关于") {
                LabeledContent("版本", value: Self.appVersion)
                LabeledContent("构建", value: Self.buildNumber)
                LabeledContent("Flutter 版对照", value: "1.7.2+704")
            }
        }
        .navigationTitle("设置")
    }

    private static var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private static var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
    }
}
