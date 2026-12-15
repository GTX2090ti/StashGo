import SwiftUI

/// 区块标题（对齐 Flutter 的 `SectionTitle`）。
struct SectionTitle: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.headline)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 可折叠区块（对齐 Flutter 的 `FoldSection`）：标题 + 摘要 + 展开内容。
struct FoldSection<Content: View>: View {
    let title: String
    var summary: String = ""
    let content: Content

    @State private var isOpen: Bool

    init(
        _ title: String,
        summary: String = "",
        initiallyOpen: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.summary = summary
        self.content = content()
        _isOpen = State(initialValue: initiallyOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { isOpen.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.headline)
                    if !summary.isEmpty {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // 整行当一个可展开控件读：标题 + 摘要，展开状态用 selected 特征表达。
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(summary)
            .accessibilityAddTraits(isOpen ? [.isSelected] : [])
            .padding(.top, 14)
            .padding(.bottom, 4)

            if isOpen {
                VStack(alignment: .leading, spacing: 6) {
                    content
                }
                .padding(.bottom, 6)
            }
        }
    }
}

/// 「标签 / 值」信息行（对齐 Flutter 的 `InfoRow`）。
struct InfoRow: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .leading)
            Text(value)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .padding(.vertical, 2)
        // 合成一条「标签：值」，避免 VoiceOver 分成两次朗读。
        .accessibilityElement(children: .combine)
    }
}

/// 可点击胶囊（演员 / 标签）。
struct TapChip: View {
    enum Kind {
        case performer
        case tag

        var foreground: Color {
            switch self {
            case .performer: return .accentColor
            case .tag: return Color(red: 1.0, green: 0.62, blue: 0.04)
            }
        }
    }

    let label: String
    var kind: Kind = .tag
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.footnote)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(kind.foreground.opacity(0.14), in: Capsule())
                .foregroundStyle(kind.foreground)
        }
        .buttonStyle(.plain)
    }
}

/// 分页列表底部状态：加载中 / 已经到底 / 失败重试。
struct ListFooter: View {
    var isLoading = false
    var errorMessage = ""
    var isEmpty = false
    var onRetry: () -> Void = {}

    @Environment(SettingsStore.self) private var settings

    private var language: AppLanguage { settings.language }

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .accessibilityLabel(L10n.t("加载中…", language))
            } else if !errorMessage.isEmpty {
                Button(L10n.t("加载失败，点击重试", language)) { onRetry() }
                    .font(.footnote)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
            } else if !isEmpty {
                Text(L10n.t("已经到底了", language))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

/// 通用加载 / 空态 / 错误态。
struct StatusView: View {
    var isLoading = false
    var message: String = ""
    var onRetry: (() -> Void)?

    @Environment(SettingsStore.self) private var settings

    private var language: AppLanguage { settings.language }

    var body: some View {
        VStack(spacing: 12) {
            if isLoading {
                ProgressView()
                Text(L10n.t("加载中…", language)).font(.footnote).foregroundStyle(.secondary)
            } else {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(message)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                if let onRetry {
                    Button(L10n.t("重试", language), action: onRetry)
                        .buttonStyle(.bordered)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

/// 轻提示：底部浮一条，1.8 秒后自动消失。
private struct ToastModifier: ViewModifier {
    @Binding var message: String?
    var isError: Bool

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(isError ? Color.red : Color.primary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 24)
                    .transition(.opacity)
                    .accessibilityElement()
                    .accessibilityLabel(message)
                    .task(id: message) {
                        // VoiceOver 用户看不到浮层，主动播报一次。
                        AccessibilityNotification.Announcement(message).post()
                        try? await Task.sleep(for: .seconds(1.8))
                        self.message = nil
                    }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: message)
    }
}

extension View {
    func toast(_ message: Binding<String?>, isError: Bool = false) -> some View {
        modifier(ToastModifier(message: message, isError: isError))
    }
}

/// 自适应列数：手机 2 列，iPad 按宽度最多 6 列（与 Flutter 的 `adaptiveColumnCount` 一致）。
enum AdaptiveGrid {
    static func columnCount(for width: CGFloat) -> Int {
        if width >= 1400 { return 6 }
        if width >= 1100 { return 5 }
        if width >= 800 { return 4 }
        if width >= 600 { return 3 }
        return 2
    }

    static func columns(_ count: Int, spacing: CGFloat = 10) -> [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: spacing, alignment: .top),
            count: max(2, count)
        )
    }
}
