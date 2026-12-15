import SwiftUI

/// 削刮器包页：已安装列表 + 索引源搜索安装 + 安装进度。
///
/// 安装后自动 `reloadScrapers`，不必重启容器；依赖会按 `requires` 自动补齐。
struct ScraperPackagesView: View {
    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @State private var model: ScraperPackagesModel?
    @State private var tab = 0
    @State private var showInstallConfirm = false

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("削刮器包")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard model == nil else { return }
            let created = ScraperPackagesModel(api: session.api)
            model = created
            await created.load()
        }
    }

    @ViewBuilder
    private func content(_ model: ScraperPackagesModel) -> some View {
        @Bindable var model = model

        Group {
            if model.isLoading, !model.isLoaded {
                StatusView(isLoading: true, message: "")
            } else if !model.errorMessage.isEmpty {
                StatusView(message: model.errorMessage) {
                    Task { await model.load() }
                }
            } else {
                VStack(spacing: 0) {
                    Picker("视图", selection: $tab) {
                        Text(L10n.t("已安装 ({count})", settings.language, ["count": model.installed.count])).tag(0)
                        Text(L10n.t(
                            "可安装 ({count})",
                            settings.language,
                            ["count": model.isLoadingAvailable ? "…" : "\(model.available.count)"]
                        )).tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)

                    if tab == 0 {
                        installedList(model)
                    } else {
                        availableList(model)
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Picker("排序方式", selection: $model.sort) {
                        ForEach(ScraperPackageSort.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .disabled(model.isLoading || model.isInstalling)
                .accessibilityLabel("排序方式")

                Button {
                    Task { await model.reloadScrapers() }
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .disabled(model.isLoading || model.isInstalling)
                .accessibilityLabel("重新加载削刮器")

                Button {
                    Task { await model.load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(model.isLoading || model.isInstalling)
                .accessibilityLabel("刷新")
            }
        }
        .confirmationDialog(
            L10n.t("安装 {count} 个包", settings.language, ["count": model.installPlan.count]),
            isPresented: $showInstallConfirm,
            titleVisibility: .visible
        ) {
            Button("安装") {
                Task { await model.install() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(installSummary(model))
        }
        .toast($model.toastMessage, isError: model.toastIsError)
    }

    // MARK: - 已安装

    @ViewBuilder
    private func installedList(_ model: ScraperPackagesModel) -> some View {
        if model.installed.isEmpty {
            ContentUnavailableView(
                "未安装削刮器包",
                systemImage: "shippingbox",
                description: Text("切到「可安装」从索引源搜索并安装。")
            )
        } else {
            List {
                ForEach(model.sortedInstalled) { package in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(package.display)
                            .font(.body.weight(.semibold))
                        if !package.metaLine.isEmpty {
                            Text(package.metaLine)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !package.synopsis.isEmpty {
                            Text(package.synopsis)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        if !package.requires.isEmpty {
                            Text(L10n.t("依赖：{deps}", settings.language, ["deps": package.requires.joined(separator: "、")]))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .refreshable { await model.load() }
        }
    }

    // MARK: - 可安装

    @ViewBuilder
    private func availableList(_ model: ScraperPackagesModel) -> some View {
        @Bindable var model = model

        List {
            Section {
                TextField("包索引地址（…/index.yml）", text: $model.sourceURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { Task { await model.loadAvailable() } }
                Button {
                    Task { await model.loadAvailable() }
                } label: {
                    Label("加载可安装包", systemImage: "arrow.down.circle")
                }
                .disabled(model.isLoadingAvailable || model.isInstalling)
            } header: {
                Text("索引源")
            } footer: {
                Text("必须填完整 URL：传本地路径服务端会报 unsupported protocol scheme。")
            }

            if !model.sources.filter({ !$0.url.isEmpty }).isEmpty {
                Section("服务端已配置的源") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(model.sources.filter { !$0.url.isEmpty }) { source in
                                Button(source.displayName) {
                                    model.sourceURL = source.url
                                    Task { await model.loadAvailable() }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(model.isInstalling)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if model.isInstalling {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.installMessage)
                            .font(.footnote)
                        ProgressView()
                    }
                }
            }

            Section {
                if model.isLoadingAvailable {
                    HStack {
                        ProgressView()
                        Text("正在读取索引…").font(.footnote).foregroundStyle(.secondary)
                    }
                } else if !model.availableError.isEmpty {
                    Text(L10n.t("可安装包加载失败：{error}", settings.language, ["error": model.availableError]))
                        .font(.footnote)
                        .foregroundStyle(.orange)
                } else if model.filteredAvailable.isEmpty {
                    Text(model.available.isEmpty ? "该索引没有可安装的包" : "没有匹配的包")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                ForEach(model.filteredAvailable) { package in
                    packageRow(package, model: model)
                }
            } header: {
                Text("可安装")
            }
        }
        .searchable(
            text: $model.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: L10n.t("在已加载的 {count} 个包里搜索", settings.language, ["count": model.available.count])
        )
        .safeAreaInset(edge: .bottom) {
            if !model.picked.isEmpty {
                HStack(spacing: 12) {
                    Button("清空") { model.clearPicks() }
                        .disabled(model.isInstalling)
                    Spacer()
                    Button {
                        showInstallConfirm = true
                    } label: {
                        Label(
                            L10n.t("安装 {count} 个", settings.language, ["count": model.picked.count]),
                            systemImage: "arrow.down.app"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isInstalling)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
    }

    private func packageRow(
        _ package: ScraperPackage,
        model: ScraperPackagesModel
    ) -> some View {
        Button {
            model.togglePick(package)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: model.isPicked(package) ? "checkmark.circle.fill" : "circle")
                    .accessibilityHidden(true)
                    .foregroundStyle(model.isPicked(package) ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(package.display)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.primary)
                        Spacer(minLength: 0)
                        if model.isInstalled(package) {
                            Text("已安装")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if !package.metaLine.isEmpty {
                        Text(package.metaLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !package.synopsis.isEmpty {
                        Text(package.synopsis)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if !package.requires.isEmpty {
                        Text(L10n.t("依赖：{deps}", settings.language, ["deps": package.requires.joined(separator: "、")]))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(model.isInstalling)
        // 勾选状态用「已选中」特征表达，VoiceOver 不必靠左侧圆点判断。
        .accessibilityAddTraits(model.isPicked(package) ? [.isSelected] : [])
    }

    private func installSummary(_ model: ScraperPackagesModel) -> String {
        let plan = model.installPlan
        var text = plan.map(\.display).joined(separator: "、")
        let dependencies = model.installDependencies
        if !dependencies.isEmpty {
            text += "\n\n含自动补齐的依赖：" + dependencies.map(\.display).joined(separator: "、")
        }
        text += "\n\n安装后会自动重新加载削刮器，无需重启容器。"
        return text
    }
}
