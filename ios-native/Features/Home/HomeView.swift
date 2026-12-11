import SwiftUI

/// 主界面（M1 版）：只做连接诊断，短片列表在 M2 接入。
struct HomeView: View {
    @Environment(AppContainer.self) private var container
    @Environment(SettingsStore.self) private var settings

    @State private var version: String?
    @State private var state: StashAPI.State?
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            List {
                Section("服务器") {
                    if let profile = settings.currentProfile {
                        LabeledContent("档案", value: profile.name)
                        LabeledContent("内网", value: profile.lanURL.isEmpty ? "未填写" : URLNormalizer.displayHost(profile.lanURL))
                        LabeledContent("外网", value: profile.wanURL.isEmpty ? "未填写" : URLNormalizer.displayHost(profile.wanURL))
                    } else {
                        Text("没有选中档案")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("连接状态") {
                    if isLoading {
                        HStack {
                            ProgressView()
                            Text("正在读取版本…").foregroundStyle(.secondary)
                        }
                    } else if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    } else if let version {
                        LabeledContent("Stash 版本", value: version)
                        if let state {
                            LabeledContent("当前地址", value: state.activeSlot.label)
                            if let latency = state.latencyMs[state.activeSlot] {
                                LabeledContent("往返延迟", value: "\(latency) ms")
                            }
                            if state.consecutiveFailures > 0 {
                                LabeledContent("连续失败", value: "\(state.consecutiveFailures) 次")
                                    .foregroundStyle(.orange)
                            }
                        }
                    } else {
                        Text("尚未连接").foregroundStyle(.secondary)
                    }

                    Button("重新检测") {
                        Task { await refresh() }
                    }
                    .disabled(isLoading)

                    if !settings.lastSwitchReason.isEmpty {
                        LabeledContent("上次选路", value: settings.lastSwitchReason)
                            .font(.footnote)
                    }
                }

                Section {
                    Text("短片列表、详情、编辑与批量操作按 FEATURE_MAP 的 P0 顺序在 M2 接入。当前构建只验证数据层与选路。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("下一步")
                }
            }
            .navigationTitle(settings.currentProfile?.name ?? "StashGo")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
            .task { await refresh() }
            .refreshable { await refresh() }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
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
                reason: "\(snapshot.activeSlot.label) 直连",
                latencyMs: snapshot.latencyMs[snapshot.activeSlot] ?? -1
            )
        } catch {
            version = nil
            state = nil
            errorMessage = (error as? StashError)?.errorDescription ?? error.localizedDescription
        }
    }
}
