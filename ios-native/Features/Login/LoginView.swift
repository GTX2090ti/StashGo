import SwiftUI

struct LoginView: View {
    @Environment(AppContainer.self) private var container
    @Environment(SettingsStore.self) private var settings
    @State private var model: LoginModel?

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    form(model: model)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("连接服务器")
        }
        .task { @MainActor in
            if model == nil {
                model = LoginModel(container: container)
            }
        }
    }

    @ViewBuilder
    private func form(model: LoginModel) -> some View {
        @Bindable var model = model

        Form {
            Section {
                TextField("档案名称", text: $model.serverName)
                    .textInputAutocapitalization(.never)
            } header: {
                Text("档案")
            } footer: {
                Text("给这台 Stash 起个名字，之后可以在设置里切回。")
            }

            Section {
                TextField("http://192.168.2.180:9999", text: $model.lanURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("https://example.com/stash（可选）", text: $model.wanURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("地址")
            } footer: {
                Text("内网填局域网地址，外网填域名或公网地址。两个都填时，连不上会自动换另一条。路径前缀（如 /stash）要保留。")
            }

            Section {
                SecureField("API Key", text: $model.apiKey)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            } header: {
                Text("认证")
            } footer: {
                Text("API Key 存在钥匙串里，不会写进配置文件。")
            }

            Section {
                Button {
                    Task { await model.connect() }
                } label: {
                    HStack {
                        Text(model.isBusy ? "正在连接…" : "连接")
                        Spacer()
                        if model.isBusy { ProgressView() }
                    }
                }
                .disabled(model.isBusy || !model.canSubmit)

                switch model.phase {
                case .idle:
                    EmptyView()
                case .succeeded(let version):
                    Label(
                        L10n.t("已连接 · Stash {version}", settings.language, ["version": version]),
                        systemImage: "checkmark.circle.fill"
                    )
                        .foregroundStyle(.green)
                case .failed(let message):
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                case .testing:
                    EmptyView()
                }
            }
        }
    }
}
