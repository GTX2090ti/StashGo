import SwiftUI

/// 标签详情：标签名 + 相关短片（`tags INCLUDES_ALL depth -1`，与 Flutter 一致）。
struct TagDetailView: View {
    let tagID: String
    var openScene: (String) -> Void = { _ in }

    @Environment(AppSession.self) private var session
    @State private var model: LibraryDetailModel<Tag>?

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
                let created = LibraryDetailModel<Tag>(loader: { try await session.api.tag(id: tagID) })
                model = created
                await created.load()
            }
        }
    }

    @ViewBuilder
    private func content(_ model: LibraryDetailModel<Tag>) -> some View {
        @Bindable var model = model

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if model.isLoading, model.item == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else if let tag = model.item {
                    Text("#\(tag.name)")
                        .font(.title2.weight(.bold))
                        .padding(.horizontal, 16)
                        .padding(.top, 10)

                    EntityScenesView(
                        sceneFilter: [
                            "tags": .object([
                                "value": .array([.string(tagID)]),
                                "modifier": "INCLUDES_ALL",
                                "depth": .int(-1)
                            ])
                        ],
                        openScene: openScene
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                } else {
                    StatusView(
                        message: model.errorMessage.isEmpty ? "加载失败" : model.errorMessage,
                        onRetry: { Task { await model.load() } }
                    )
                }
            }
        }
        .navigationTitle(model.item.map { "#\($0.name)" } ?? "标签详情")
        .navigationBarTitleDisplayMode(.inline)
        .toast($model.toastMessage, isError: model.toastIsError)
    }
}
