import SwiftUI

/// 媒体库统计：两列卡片展示短片 / 图片 / 演员 / 工作室 / 分组 / 播放等计数。
///
/// 与 Flutter 的 `stats_page.dart` 对齐：13 张卡片、数字原样、体积按时长格式化，
/// 失败时显示「统计查询失败」+ 错误详情 + 重试。
struct StatsView: View {
    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings

    @State private var model: StatsModel?

    private var language: AppLanguage { settings.language }

    var body: some View {
        Group {
            if let model {
                content(model)
            } else {
                ProgressView()
            }
        }
        .navigationTitle(L10n.t("统计", language))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model?.load() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(model?.isLoading ?? true)
                .accessibilityLabel(L10n.t("刷新", language))
            }
        }
        .task {
            guard model == nil else { return }
            let created = StatsModel(api: session.api)
            model = created
            await created.load()
        }
    }

    @ViewBuilder
    private func content(_ model: StatsModel) -> some View {
        if model.isLoading, model.stats == nil {
            StatusView(isLoading: true)
        } else if let stats = model.stats {
            grid(stats)
        } else {
            failure(model)
        }
    }

    private func grid(_ stats: LibraryStats) -> some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: 10
            ) {
                ForEach(items(stats)) { item in
                    card(item)
                }
            }
            .padding(12)
        }
        .refreshable { await model?.load() }
    }

    private func failure(_ model: StatsModel) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.title2)
                .foregroundStyle(.red)
                .accessibilityHidden(true)
            Text(L10n.t("统计查询失败", language))
                .font(.headline)
            Text(model.errorMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(L10n.t("重试", language)) {
                Task { await model.load() }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func card(_ item: StatItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: item.systemImage)
                    .font(.caption)
                    .accessibilityHidden(true)
                Text(item.label)
                    .font(.caption)
                    .lineLimit(1)
            }
            .foregroundStyle(.secondary)

            Spacer(minLength: 4)

            Text(item.value)
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 86, alignment: .leading)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color(.separator).opacity(0.4), lineWidth: 0.5)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.label)
        .accessibilityValue(item.value)
    }

    // MARK: - 卡片数据

    private struct StatItem: Identifiable {
        let id: String
        let label: String
        let value: String
        let systemImage: String
    }

    private func items(_ stats: LibraryStats) -> [StatItem] {
        [
            StatItem(
                id: "scenes",
                label: L10n.t("短片", language),
                value: StatsFormat.number(stats.sceneCount),
                systemImage: "film"
            ),
            StatItem(
                id: "sceneDuration",
                label: L10n.t("短片总时长", language),
                value: StatsFormat.duration(stats.scenesDuration, language: language),
                systemImage: "timer"
            ),
            StatItem(
                id: "sceneSize",
                label: L10n.t("短片体积", language),
                value: StatsFormat.size(stats.scenesSize),
                systemImage: "externaldrive"
            ),
            StatItem(
                id: "images",
                label: L10n.t("图片", language),
                value: StatsFormat.number(stats.imageCount),
                systemImage: "photo"
            ),
            StatItem(
                id: "imageSize",
                label: L10n.t("图片体积", language),
                value: StatsFormat.size(stats.imagesSize),
                systemImage: "externaldrive"
            ),
            StatItem(
                id: "galleries",
                label: L10n.t("画廊", language),
                value: StatsFormat.number(stats.galleryCount),
                systemImage: "rectangle.stack"
            ),
            StatItem(
                id: "performers",
                label: L10n.t("演员", language),
                value: StatsFormat.number(stats.performerCount),
                systemImage: "person"
            ),
            StatItem(
                id: "studios",
                label: L10n.t("工作室", language),
                value: StatsFormat.number(stats.studioCount),
                systemImage: "building.2"
            ),
            StatItem(
                id: "groups",
                label: L10n.t("分组", language),
                value: StatsFormat.number(stats.groups),
                systemImage: "folder"
            ),
            StatItem(
                id: "tags",
                label: L10n.t("标签", language),
                value: StatsFormat.number(stats.tagCount),
                systemImage: "tag"
            ),
            StatItem(
                id: "played",
                label: L10n.t("已播放短片", language),
                value: StatsFormat.number(stats.scenesPlayed),
                systemImage: "play.circle"
            ),
            StatItem(
                id: "plays",
                label: L10n.t("播放次数", language),
                value: StatsFormat.number(stats.totalPlayCount),
                systemImage: "repeat"
            ),
            StatItem(
                id: "playDuration",
                label: L10n.t("累计播放时长", language),
                value: StatsFormat.duration(stats.totalPlayDuration, language: language),
                systemImage: "clock.arrow.circlepath"
            ),
        ]
    }
}
