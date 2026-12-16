import SwiftUI

/// 工作室详情：图标 + 短片数 / 评分 + 上级 / 子工作室 + 相关短片。
/// 工具栏提供编辑 / 收藏 / 删除；削刮入口在子工作室下方（与 Flutter 一致）。
struct StudioDetailView: View {
    let studioID: String
    var onChanged: () -> Void = {}
    var openScene: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var model: LibraryDetailModel<Studio>?
    @State private var showDeleteConfirm = false
    @State private var showScrape = false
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
                let created = LibraryDetailModel<Studio>(
                    loader: { try await session.api.studio(id: studioID) },
                    favoriteState: { $0.favorite },
                    favoriteWriter: { studio, value in
                        try await session.api.updateStudio(
                            id: studio.id,
                            fields: ["favorite": .bool(value)]
                        )
                    },
                    deleter: { studio in
                        try await session.api.deleteStudio(id: studio.id)
                    }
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
    private func content(_ model: LibraryDetailModel<Studio>) -> some View {
        @Bindable var model = model

        Group {
            if model.isLoading, model.item == nil {
                StatusView(isLoading: true, message: "")
            } else if let studio = model.item {
                detail(studio)
            } else {
                StatusView(
                    message: model.errorMessage.isEmpty ? "加载失败" : model.errorMessage,
                    onRetry: { Task { await model.load() } }
                )
            }
        }
        .navigationTitle(model.item?.name ?? "工作室详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.item != nil {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    NavigationLink(value: LibraryRoute.studioEdit(studioID)) {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("编辑工作室")

                    Button {
                        Task { await model.toggleFavorite() }
                    } label: {
                        Image(systemName: model.isFavorite ? "star.fill" : "star")
                    }
                    .accessibilityLabel(model.isFavorite ? "取消收藏" : "收藏")

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("删除工作室")
                }
            }
        }
        .confirmationDialog("删除工作室", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                Task {
                    if await model.delete() {
                        onChanged()
                        dismiss()
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text(L10n.t(
                "确定删除「{name}」吗？\n已有短片不会受影响，但工作室档案会被永久删除。",
                settings.language,
                ["name": model.item?.name ?? L10n.t("此工作室", settings.language)]
            ))
        }
        .sheet(isPresented: $showScrape) {
            if let studio = model.item {
                ScrapeView(
                    kind: .studio,
                    targetID: studio.id,
                    targetTitle: studio.name
                ) { message in
                    Task { await model.load() }
                    onChanged()
                    model.showToast(message)
                }
            }
        }
        .toast($model.toastMessage, isError: model.toastIsError)
    }

    private func detail(_ studio: Studio) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if studio.imagePath.isEmpty {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(.secondarySystemBackground))
                            .overlay {
                                Text(studio.name.isEmpty ? "S" : String(studio.name.prefix(1)))
                                    .font(.system(size: 48, weight: .bold))
                                    .foregroundStyle(.secondary)
                            }
                    } else {
                        RemoteImage(rawPath: studio.imagePath, contentMode: .fill)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
                .frame(width: 160, height: 160)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 8)

                Text(studio.name)
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 10)

                if studio.sceneCount > 0 {
                    Text(L10n.t("短片数：{count}", settings.language, ["count": studio.sceneCount]))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                if studio.rating100 > 0 {
                    Text(L10n.t("评分：{rating}", settings.language, ["rating": Formatters.rating(studio.rating100)]))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                if !studio.parentID.isEmpty {
                    NavigationLink(value: LibraryRoute.studio(studio.parentID)) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.left.square")
                                .font(.caption)
                            Text(L10n.t("上级工作室：{name}", settings.language, ["name": studio.parentName]))
                                .font(.footnote)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain)
                }

                if !studio.childStudios.isEmpty {
                    SectionTitle(L10n.t("子工作室（{count}）", settings.language, ["count": studio.childStudios.count]))
                    ForEach(studio.childStudios) { child in
                        NavigationLink(value: LibraryRoute.studio(child.id)) {
                            HStack(spacing: 10) {
                                RemoteImage(rawPath: child.imagePath, contentMode: .fill)
                                    .frame(width: 40, height: 40)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                Text(child.name)
                                    .font(.footnote)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Button {
                    showScrape = true
                } label: {
                    Label(L10n.t("削刮（Stash-box）", settings.language), systemImage: "sparkle.magnifyingglass")
                }
                .buttonStyle(.bordered)
                .font(.subheadline)
                .padding(.top, 8)

                EntityScenesView(
                    sceneFilter: [
                        "studios": .object([
                            "value": .array([.string(studioID)]),
                            "modifier": "INCLUDES",
                            "depth": .int(-1)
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
