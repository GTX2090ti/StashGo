import SwiftUI

/// 去重（Duplicate Finder）：按 phash 距离 + 时长差查找疑似重复短片，
/// 支持组内选保留项合并与删除。入口在设置 → 媒体库工具。
struct DuplicatesView: View {
    private enum PendingAction: Identifiable {
        case merge(Int)
        case delete(Scene)

        var id: String {
            switch self {
            case .merge(let index): return "merge-\(index)"
            case .delete(let scene): return "delete-\(scene.id)"
            }
        }

        var title: String {
            switch self {
            case .merge: return "合并重复短片"
            case .delete: return "删除短片"
            }
        }
    }

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @State private var model: DuplicatesModel?
    @State private var pendingAction: PendingAction?

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .task {
            if model == nil {
                model = DuplicatesModel(api: session.api)
            }
        }
    }

    @ViewBuilder
    private func content(_ model: DuplicatesModel) -> some View {
        @Bindable var model = model
        let isPresented = Binding<Bool>(
            get: { pendingAction != nil },
            set: { if !$0 { pendingAction = nil } }
        )

        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                configCard(model)

                if !model.errorMessage.isEmpty {
                    Text(L10n.t("搜索失败：{error}", settings.language, ["error": model.errorMessage]))
                        .font(.footnote)
                        .foregroundStyle(Color(red: 0.9, green: 0.33, blue: 0.24))
                }

                if !model.isSearching, model.errorMessage.isEmpty, model.groups.isEmpty {
                    Text("未搜索。设置匹配条件后点击「查找重复短片」。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                }

                if !model.groups.isEmpty {
                    Text(L10n.t("发现 {count} 组疑似重复", settings.language, ["count": model.groups.count]))
                        .font(.headline)
                        .padding(.top, 4)
                    ForEach(Array(model.groups.enumerated()), id: \.offset) { index, group in
                        groupCard(model, groupIndex: index, group: group)
                    }
                }
            }
            .padding(14)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("去重")
        .navigationBarTitleDisplayMode(.inline)
        .toast($model.toastMessage, isError: model.toastIsError)
        .alert(
            pendingAction?.title ?? "",
            isPresented: isPresented,
            presenting: pendingAction
        ) { action in
            switch action {
            case .merge(let index):
                Button("取消", role: .cancel) {}
                Button("合并") {
                    Task { _ = await model.merge(groupIndex: index) }
                }
            case .delete(let scene):
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    Task { await delete(model, scene: scene) }
                }
            }
        } message: { action in
            switch action {
            case .merge(let index):
                Text(mergeMessage(model, groupIndex: index))
            case .delete:
                Text("仅从库中移除记录，不删除磁盘文件。")
            }
        }
    }

    private func mergeMessage(_ model: DuplicatesModel, groupIndex: Int) -> String {
        guard groupIndex < model.groups.count else { return "" }
        let count = max(0, model.groups[groupIndex].count - 1)
        return L10n.t(
            "将 {count} 个短片合并到「{title}」，合并后保留元数据（演员/标签/收藏），多余文件从库中移除。\n\n继续吗？",
            settings.language,
            [
                "count": count,
                "title": model.destinationTitle(groupIndex: groupIndex)
            ]
        )
    }

    private func delete(_ model: DuplicatesModel, scene: Scene) async {
        guard let groupIndex = model.groups.firstIndex(where: { group in
            group.contains { $0.id == scene.id }
        }), let sceneIndex = model.groups[groupIndex].firstIndex(where: { $0.id == scene.id }) else {
            return
        }
        await model.delete(groupIndex: groupIndex, sceneIndex: sceneIndex)
    }

    // MARK: - 条件

    private func configCard(_ model: DuplicatesModel) -> some View {
        @Bindable var model = model

        return VStack(alignment: .leading, spacing: 10) {
            Text("匹配条件")
                .font(.headline)

            Text("phash 距离（越小越严格）")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Picker("phash 距离", selection: $model.distance) {
                Text("精确").tag(0)
                Text("严格").tag(8)
                Text("接近").tag(16)
                Text("较远").tag(24)
            }
            .pickerStyle(.segmented)

            Text("时长差（秒）")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Picker("时长差", selection: $model.durationDiff) {
                ForEach(DuplicatesModel.durationOptions, id: \.self) { value in
                    Text("\(Int(value))").tag(value)
                }
            }
            .pickerStyle(.segmented)

            Button {
                Task { await model.search() }
            } label: {
                HStack(spacing: 6) {
                    if model.isSearching {
                        ProgressView()
                    } else {
                        Image(systemName: "magnifyingglass")
                        .accessibilityHidden(true)
                    }
                    Text(model.isSearching ? "搜索中…" : "查找重复短片")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isSearching)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - 分组

    private func groupCard(
        _ model: DuplicatesModel,
        groupIndex: Int,
        group: [Scene]
    ) -> some View {
        let keep = model.keepIndex(for: groupIndex)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.doc")
                    .accessibilityHidden(true)
                    .font(.footnote)
                    .foregroundStyle(.tint)
                Text(L10n.t(
                    "重复组 {index}（{count} 个短片）",
                    settings.language,
                    ["index": groupIndex + 1, "count": group.count]
                ))
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if group.count > 1 {
                    Button("合并到保留项") {
                        pendingAction = .merge(groupIndex)
                    }
                    .font(.caption)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(model.isBusy)
                }
            }

            Divider()

            ForEach(Array(group.enumerated()), id: \.offset) { sceneIndex, scene in
                sceneRow(
                    model,
                    groupIndex: groupIndex,
                    sceneIndex: sceneIndex,
                    scene: scene,
                    keep: keep,
                    multi: group.count > 1
                )
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private func sceneRow(
        _ model: DuplicatesModel,
        groupIndex: Int,
        sceneIndex: Int,
        scene: Scene,
        keep: Int,
        multi: Bool
    ) -> some View {
        HStack(spacing: 10) {
            RemoteImage(rawPath: scene.paths.raw, contentMode: .fill)
                .frame(width: 64, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(displayTitle(scene))
                    .font(.footnote)
                    .lineLimit(1)
                let meta = metaText(scene)
                if !meta.isEmpty {
                    Text(meta)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            if multi {
                Button {
                    model.setKeep(groupIndex: groupIndex, sceneIndex: sceneIndex)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: keep == sceneIndex ? "record.circle" : "circle")
                        Text(keep == sceneIndex ? "保留" : "保留?")
                            .font(.caption2)
                    }
                    .foregroundStyle(keep == sceneIndex ? Color.accentColor : .secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("设为保留项")

                Button(role: .destructive) {
                    pendingAction = .delete(scene)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("删除此短片")
                .disabled(model.isBusy)
            }
        }
        .padding(.vertical, 4)
    }

    private func displayTitle(_ scene: Scene) -> String {
        if !scene.title.isEmpty { return scene.title }
        if let path = scene.files.first?.path, !path.isEmpty {
            return path.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? path
        }
        return scene.id
    }

    private func metaText(_ scene: Scene) -> String {
        var parts: [String] = []
        if scene.duration > 0 { parts.append(Formatters.duration(Double(scene.duration))) }
        if let size = scene.files.first?.size, size > 0 { parts.append(Formatters.fileSize(size)) }
        if !scene.date.isEmpty { parts.append(scene.date) }
        return parts.joined(separator: " · ")
    }
}
