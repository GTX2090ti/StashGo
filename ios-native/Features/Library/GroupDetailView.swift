import SwiftUI

/// 集合详情：封面 + 基本信息 + 工作室 / 标签 / 简介 / 链接 + 相关短片。
/// 与 Flutter 一致，只提供编辑入口（集合没有删除操作）。
struct GroupDetailView: View {
    let groupID: String
    var openScene: (String) -> Void = { _ in }
    var openTag: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @State private var model: LibraryDetailModel<SceneGroup>?
    @State private var didAppear = false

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
                let created = LibraryDetailModel<SceneGroup>(
                    loader: { try await session.api.group(id: groupID) }
                )
                model = created
                await created.load()
            }
        }
        .onAppear {
            if didAppear, let model {
                Task { await model.load() }
            } else {
                didAppear = true
            }
        }
    }

    @ViewBuilder
    private func content(_ model: LibraryDetailModel<SceneGroup>) -> some View {
        @Bindable var model = model

        Group {
            if model.isLoading, model.item == nil {
                StatusView(isLoading: true, message: "")
            } else if let group = model.item {
                detail(group)
            } else {
                StatusView(
                    message: model.errorMessage.isEmpty ? "加载失败" : model.errorMessage,
                    onRetry: { Task { await model.load() } }
                )
            }
        }
        .navigationTitle(model.item?.name ?? "集合详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let group = model.item {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: LibraryRoute.groupEdit(group)) {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("编辑集合")
                }
            }
        }
        .toast($model.toastMessage, isError: model.toastIsError)
    }

    private func detail(_ group: SceneGroup) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if group.frontImagePath.isEmpty {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(.secondarySystemBackground))
                            .overlay {
                                Image(systemName: "rectangle.stack")
                                    .font(.system(size: 44))
                                    .foregroundStyle(.secondary)
                            }
                    } else {
                        RemoteImage(rawPath: group.frontImagePath, contentMode: .fill)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .frame(width: 160, height: 160)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 8)

                Text(group.name)
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 10)

                if !group.aliases.isEmpty {
                    Text(group.aliases)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                if group.rating100 > 0 {
                    Text(L10n.t("评分：{rating}", settings.language, ["rating": Formatters.rating(group.rating100)]))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                InfoRow("短片数", "\(group.sceneCount)")
                if !group.date.isEmpty { InfoRow("日期", group.date) }
                if group.duration > 0 {
                    InfoRow("时长", Formatters.duration(Double(group.duration)))
                }
                if !group.director.isEmpty { InfoRow("导演", group.director) }

                if let studio = group.studio, !studio.name.isEmpty {
                    SectionTitle("工作室")
                    NavigationLink(value: LibraryRoute.studio(studio.id)) {
                        Text(studio.name)
                            .font(.subheadline)
                            .foregroundStyle(.tint)
                    }
                    .buttonStyle(.plain)
                }

                if !group.tags.isEmpty {
                    SectionTitle(L10n.t("标签（{count}）", settings.language, ["count": group.tags.count]))
                    FlowLayout(spacing: 8) {
                        ForEach(group.tags) { tag in
                            TapChip(label: tag.name) { openTag(tag.id) }
                        }
                    }
                }

                if !group.synopsis.isEmpty {
                    SectionTitle("简介")
                    Text(group.synopsis)
                        .font(.footnote)
                        .lineSpacing(3)
                        .textSelection(.enabled)
                }

                if !group.urls.isEmpty {
                    SectionTitle("URL")
                    ForEach(group.urls, id: \.self) { url in
                        Text(url)
                            .font(.footnote)
                            .foregroundStyle(.tint)
                            .lineLimit(2)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                EntityScenesView(
                    sceneFilter: [
                        "groups": .object([
                            "value": .array([.string(groupID)]),
                            "modifier": "INCLUDES"
                        ])
                    ],
                    openScene: openScene
                )
                .padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
    }
}
