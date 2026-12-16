import SwiftUI

/// 演员详情：头像 + 六组折叠信息 + 相关短片，工具栏提供收藏 / 合并 / 删除。
/// 编辑 / 削刮按钮在标题下的按钮行（与 Flutter 一致）。
///
/// 折叠分组与 Flutter 的 `performer_detail_page.dart` 一致：
/// 基本信息（常开）、身体数据、职业生涯、链接、标签、档案（简介 + 统计）。
struct PerformerDetailView: View {
    let performerID: String
    var onChanged: () -> Void = {}
    var openScene: (String) -> Void = { _ in }
    var openTag: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var model: LibraryDetailModel<Performer>?
    @State private var showAllAliases = false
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
                let created = LibraryDetailModel<Performer>(
                    loader: { try await session.api.performer(id: performerID) },
                    favoriteState: { $0.favorite },
                    favoriteWriter: { performer, value in
                        try await session.api.updatePerformer(
                            id: performer.id,
                            fields: ["favorite": .bool(value)]
                        )
                    },
                    deleter: { performer in
                        try await session.api.deletePerformer(id: performer.id)
                    }
                )
                model = created
                await created.load()
            }
        }
        .onAppear {
            // 从编辑 / 合并页返回时静默刷新；首次出现交给上面的 task。
            if didAppear, let model {
                Task { await model.load() }
            } else {
                didAppear = true
            }
        }
    }

    @ViewBuilder
    private func content(_ model: LibraryDetailModel<Performer>) -> some View {
        @Bindable var model = model

        Group {
            if model.isLoading, model.item == nil {
                StatusView(isLoading: true, message: "")
            } else if let performer = model.item {
                detail(performer, model: model)
            } else {
                StatusView(
                    message: model.errorMessage.isEmpty ? "加载失败" : model.errorMessage,
                    onRetry: { Task { await model.load() } }
                )
            }
        }
        .navigationTitle(model.item?.name ?? "演员详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let performer = model.item {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        Task { await model.toggleFavorite() }
                    } label: {
                        Image(systemName: model.isFavorite ? "star.fill" : "star")
                    }
                    .accessibilityLabel(model.isFavorite ? "取消收藏" : "收藏")

                    NavigationLink(
                        value: LibraryRoute.performerMerge(id: performer.id, name: performer.name)
                    ) {
                        Image(systemName: "arrow.triangle.merge")
                    }
                    .accessibilityLabel("合并演员")

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("删除演员")
                }
            }
        }
        .confirmationDialog("删除演员", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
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
                "确定删除「{name}」吗？\n该演员不会从已有短片中移除，但演员档案会被永久删除。",
                settings.language,
                ["name": model.item?.name ?? L10n.t("此演员", settings.language)]
            ))
        }
        .sheet(isPresented: $showScrape) {
            if let performer = model.item {
                ScrapeView(
                    kind: .performer,
                    targetID: performer.id,
                    targetTitle: performer.name
                ) { message in
                    Task { await model.load() }
                    onChanged()
                    model.showToast(message)
                }
            }
        }
        .toast($model.toastMessage, isError: model.toastIsError)
    }

    // MARK: - 正文

    private func detail(_ p: Performer, model: LibraryDetailModel<Performer>) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                avatar(p)

                Text(p.name)
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 10)

                if !p.disambiguation.isEmpty {
                    Text(p.disambiguation)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                HStack(spacing: 8) {
                    NavigationLink(value: LibraryRoute.performerEdit(performerID)) {
                        Label("编辑", systemImage: "square.and.pencil")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        showScrape = true
                    } label: {
                        Text("削刮")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .font(.subheadline)
                .padding(.top, 10)

                FoldSection("基本信息", initiallyOpen: true) {
                    if !p.aliasList.isEmpty {
                        InfoRow("别名", showAllAliases ? p.aliasList.joined(separator: "、") : aliasPreview(p.aliasList))
                        if p.aliasList.count > 5 {
                            Button(showAllAliases
                                   ? L10n.t("收起", settings.language)
                                   : L10n.t("查看更多 {count} 个", settings.language, ["count": p.aliasList.count - 5])) {
                                showAllAliases.toggle()
                            }
                            .font(.caption)
                            .buttonStyle(.borderless)
                        }
                    }
                    if !p.gender.isEmpty {
                        InfoRow("性别", PerformerEnums.label(PerformerEnums.genders, p.gender))
                    }
                    if !p.birthdate.isEmpty { InfoRow("出生日期", p.birthdate) }
                    if !p.ageText.isEmpty { InfoRow("年龄", p.ageText) }
                    if !p.deathDate.isEmpty { InfoRow("去世日期", p.deathDate) }
                    if !p.country.isEmpty { InfoRow("国家", p.country) }
                    if !p.ethnicity.isEmpty { InfoRow("族裔", p.ethnicity) }
                    if p.rating100 > 0 { InfoRow("评分", Formatters.rating(p.rating100)) }
                    if p.ignoreAutoTag { InfoRow("自动打标", "已忽略") }
                }

                FoldSection("身体数据", summary: countSummary([
                    p.heightCm > 0,
                    p.weight > 0,
                    !p.measurements.isEmpty,
                    !p.fakeTits.isEmpty,
                    p.penisLength > 0,
                    !p.circumcised.isEmpty,
                    !p.eyeColor.isEmpty,
                    !p.hairColor.isEmpty
                ])) {
                    if p.heightCm > 0 { InfoRow("身高", "\(p.heightCm) cm") }
                    if p.weight > 0 { InfoRow("体重", "\(p.weight) kg") }
                    if !p.measurements.isEmpty { InfoRow("三围", p.measurements) }
                    if !p.fakeTits.isEmpty { InfoRow("隆胸", p.fakeTits) }
                    if p.penisLength > 0 {
                        InfoRow("阴茎长度", String(format: "%.1f cm", p.penisLength))
                    }
                    if !p.circumcised.isEmpty {
                        InfoRow("环切状态", PerformerEnums.label(PerformerEnums.circumcised, p.circumcised))
                    }
                    if !p.eyeColor.isEmpty { InfoRow("瞳色", p.eyeColor) }
                    if !p.hairColor.isEmpty { InfoRow("发色", p.hairColor) }
                }

                FoldSection("职业生涯", summary: countSummary([
                    !p.careerText.isEmpty,
                    !p.tattoos.isEmpty,
                    !p.piercings.isEmpty
                ])) {
                    if !p.careerText.isEmpty { InfoRow("从业年限", p.careerText) }
                    if !p.tattoos.isEmpty { InfoRow("纹身", p.tattoos) }
                    if !p.piercings.isEmpty { InfoRow("穿孔", p.piercings) }
                }

                if !p.urls.isEmpty {
                    FoldSection("链接", summary: L10n.t("{count} 个", settings.language, ["count": p.urls.count])) {
                        ForEach(p.urls, id: \.self) { url in
                            Text(url)
                                .font(.caption)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }

                if !p.tags.isEmpty {
                    FoldSection("标签", summary: L10n.t("{count} 个", settings.language, ["count": p.tags.count])) {
                        FlowLayout(spacing: 8) {
                            ForEach(p.tags) { tag in
                                TapChip(label: tag.name) { openTag(tag.id) }
                            }
                        }
                    }
                }

                FoldSection("档案", summary: p.details.isEmpty ? "统计" : "简介 + 统计") {
                    if !p.details.isEmpty {
                        Text(p.details)
                            .font(.subheadline)
                            .lineSpacing(4)
                            .textSelection(.enabled)
                    }
                    InfoRow("短片", "\(p.sceneCount)")
                    if p.imageCount > 0 { InfoRow("图片", "\(p.imageCount)") }
                    if p.galleryCount > 0 { InfoRow("相册", "\(p.galleryCount)") }
                    if p.groupCount > 0 { InfoRow("合集", "\(p.groupCount)") }
                    if p.oCounter > 0 { InfoRow("O 计数", "\(p.oCounter)") }
                    if !p.updatedAt.isEmpty { InfoRow("更新时间", Formatters.time(p.updatedAt)) }
                }

                EntityScenesView(
                    sceneFilter: [
                        "performers": .object([
                            "value": .array([.string(performerID)]),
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

    private func avatar(_ p: Performer) -> some View {
        Group {
            if p.imagePath.isEmpty {
                Circle()
                    .fill(Color(.secondarySystemBackground))
                    .overlay {
                        Text(p.name.isEmpty ? "?" : String(p.name.prefix(1)))
                            .font(.system(size: 52, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
            } else {
                RemoteImage(rawPath: p.imagePath, contentMode: .fill)
                    .clipShape(Circle())
            }
        }
        .frame(width: 160, height: 160)
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, 8)
    }

    private func aliasPreview(_ aliases: [String]) -> String {
        let show = 5
        guard aliases.count > show else { return aliases.joined(separator: "、") }
        return aliases.prefix(show).joined(separator: "、")
            + " " + L10n.t("等 {count} 个", settings.language, ["count": aliases.count])
    }

    private func countSummary(_ values: [Bool]) -> String {
        let count = values.filter { $0 }.count
        return count == 0 ? L10n.t("空", settings.language) : L10n.t("{count} 项", settings.language, ["count": count])
    }
}
