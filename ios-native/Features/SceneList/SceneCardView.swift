import Foundation
import SwiftUI

/// 短片卡片（双排列表）：16:9 封面 + 分辨率 / 时长 / 字幕 / 收藏角标 + 标题 + 演员行。
///
/// 视觉按 iOS 习惯重做（系统卡片、圆角、材质角标），字段与 Flutter 的
/// `SceneListCard` 一致，保证同屏对照时看到的是同一批信息。
/// SwiftUI 的 `View` 是 `@MainActor` 隔离的，类型因此被推断为主线程隔离，`Equatable`
/// 要求的 `nonisolated ==` 无法满足；这里把一致性本身隔离到主线程（isolated conformance），
/// `==` 保持语义不变，只在主线程（SwiftUI 求值 body 的地方）参与比较。
struct SceneCardView: View, @MainActor Equatable {
    let scene: Scene
    var isSelecting = false
    var isSelected = false
    let onTap: () -> Void

    /// 只比较渲染数据：`onTap` 每次 body 求值都会捕获新的闭包，把它算进相等
    /// 会让「刷新 / 翻页 / 勾选」时所有可见卡片一起重算（每张都带 GeometryReader 与图片）。
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.scene == rhs.scene && lhs.isSelecting == rhs.isSelecting && lhs.isSelected == rhs.isSelected
    }

    @Environment(SettingsStore.self) private var settings

    private var language: AppLanguage { settings.language }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 0) {
                cover
                    // 角标（分辨率 / 字幕 / 时长）已经在无障碍标签里复述，
                    // 这里整体隐藏，避免 VoiceOver 逐个念装饰元素。
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(scene.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        Text(scene.artistLine.isEmpty ? scene.date : scene.artistLine)
                            .lineLimit(1)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 2)
                        if scene.rating100 > 0 {
                            Label(String(format: "%.1f", Double(scene.rating100) / 20), systemImage: "star.fill")
                                .labelStyle(.titleAndIcon)
                                .foregroundStyle(.secondary)
                        }
                        if !scene.tags.isEmpty {
                            Text("#\(scene.tags.count)")
                                .foregroundStyle(.tint)
                        }
                    }
                    .font(.caption2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelecting && isSelected ? [.isSelected] : [])
    }

    private var cover: some View {
        ZStack(alignment: .topLeading) {
            RemoteImage(rawPath: scene.coverPath, contentMode: .fill)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(UnevenRoundedRectangle(
                    topLeadingRadius: 12,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 12
                ))

            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(
                        isSelected ? Color.white : Color.white.opacity(0.85),
                        isSelected ? Color.accentColor : Color.black.opacity(0.45)
                    )
                    .padding(6)
            } else {
                HStack(alignment: .top) {
                    if !scene.resolutionText.isEmpty {
                        badge(scene.resolutionText, background: Color(red: 0.24, green: 0.49, blue: 1.0))
                    }
                    Spacer()
                    if scene.organized {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.04))
                            .padding(4)
                            .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                    }
                }
                .padding(6)
            }

            VStack {
                Spacer()
                HStack {
                    if scene.hasCaption {
                        Label("字幕", systemImage: "captions.bubble")
                            .labelStyle(.titleAndIcon)
                            .font(.system(size: 10))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 4))
                    }
                    Spacer()
                    if !scene.durationText.isEmpty {
                        Text(scene.durationText)
                            .font(.system(size: 10))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .padding(6)
            }
        }
    }

    private func badge(_ text: String, background: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(background, in: RoundedRectangle(cornerRadius: 5))
    }

    private var accessibilityLabel: String {
        var parts = [scene.displayTitle, scene.date, scene.durationText, scene.resolutionText]
        if scene.organized { parts.append(L10n.t("已整理", language)) }
        return parts.filter { !$0.isEmpty }.joined(separator: "，")
    }
}
