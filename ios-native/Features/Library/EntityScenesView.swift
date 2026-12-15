import SwiftUI

/// 详情页底部的「相关短片」：两列横卡 + 无限滚动（演员 / 工作室 / 标签 / 集合共用）。
///
/// 与 Flutter 的 `RelatedScenes` 同口径：`per_page=30`、按发行日期倒序、
/// 网格本身不滚动（跟随外层详情页），滚到末尾自动续页。
struct EntityScenesView: View {
    let sceneFilter: [String: JSONValue]
    var openScene: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @State private var model: EntityScenesModel?

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            }
        }
        .task {
            if model == nil {
                let created = EntityScenesModel(api: session.api, sceneFilter: sceneFilter)
                model = created
                await created.start()
            }
        }
    }

    @ViewBuilder
    private func content(_ model: EntityScenesModel) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.items.isEmpty, !model.isLoading, model.errorMessage.isEmpty {
                SectionTitle("相关短片")
                Text("暂无相关短片")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                SectionTitle(L10n.t("短片（{total}）", settings.language, ["total": model.total]))

                LazyVGrid(columns: AdaptiveGrid.columns(2), alignment: .leading, spacing: 12) {
                    ForEach(model.items) { scene in
                        SceneCardView(scene: scene) {
                            openScene(scene.id)
                        }
                        .onAppear { model.prefetchIfNeeded(current: scene) }
                    }
                }

                if model.isLoading || model.isLoadingMore {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                } else if !model.errorMessage.isEmpty {
                    Button("加载失败，点击重试") {
                        Task { await model.loadMore() }
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
                } else if !model.items.isEmpty {
                    Text("已经到底了")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
            }
        }
    }
}
