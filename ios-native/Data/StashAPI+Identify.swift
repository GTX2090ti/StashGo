import Foundation

/// 批量识别（Identify）：按来源顺序让服务端自动匹配短片的元数据。
///
/// 字段组合逐条对齐 Flutter 的 `identifyScenes`：
/// - mutation 名优先 `metadataIdentify`（0.31+），否则 `identify`；
/// - `IdentifyMetadataInput` 有 `options` 时嵌套，否则平铺各开关；
/// - 开关只在 `IdentifyMetadataOptionsInput` 真的有该字段时才下发；
/// - `IdentifySourceInput` 是 `{ source: … }` 包装还是平铺按 introspection 决定；
/// - `sceneIDs` / `paths` 仅在 Input 支持且非空时下发；
/// - 超时 15 秒（识别提交很快，但慢服务器要留余量）。
extension StashAPI {
    static let identifyTimeout: TimeInterval = 15

    func identifyScenes(
        sources: [IdentifySource],
        options: IdentifyOptions = IdentifyOptions(),
        sceneIDs: [String]? = nil,
        paths: [String]? = nil
    ) async throws {
        let mutation = await mutationFields().contains("metadataIdentify")
            ? "metadataIdentify"
            : "identify"
        let call = Self.identifyRequest(
            mutation: mutation,
            sources: sources,
            options: options,
            sceneIDs: sceneIDs,
            paths: paths,
            inputFields: await inputFields("IdentifyMetadataInput"),
            optionFields: await inputFields("IdentifyMetadataOptionsInput"),
            sourceFields: await inputFields("IdentifySourceInput")
        )
        let _: IdentifyPayload = try await request(
            call.document,
            variables: call.variables,
            timeout: Self.identifyTimeout
        )
    }

    /// 纯拼装（不访问网络），便于用单测覆盖字段裁剪与两种来源包装。
    static func identifyRequest(
        mutation: String,
        sources: [IdentifySource],
        options: IdentifyOptions,
        sceneIDs: [String]? = nil,
        paths: [String]? = nil,
        inputFields: Set<String> = [],
        optionFields: Set<String> = [],
        sourceFields: Set<String> = []
    ) -> GraphQLRequest {
        var optionValues: [String: JSONValue] = [:]
        func putOption(_ name: String, _ value: Bool) {
            guard optionFields.contains(name) else { return }
            optionValues[name] = .bool(value)
        }
        putOption("setCoverImage", options.setCoverImage)
        putOption("setOrganized", options.setOrganized)
        putOption("skipMultipleMatches", options.skipMultipleMatches)
        putOption("skipSingleNamePerformers", options.skipSingleNamePerformers)

        let wrapSource = sourceFields.isEmpty || sourceFields.contains("source")
        let sourceValues = sources.map(\.json)
        var variables: [String: JSONValue] = [
            "sources": .array(wrapSource ? sourceValues.map { .object(["source": $0]) } : sourceValues)
        ]
        var declarations = ["$sources: [IdentifySourceInput!]!"]
        var arguments = ["sources: $sources"]

        if !optionValues.isEmpty {
            if inputFields.isEmpty || inputFields.contains("options") {
                variables["options"] = .object(optionValues)
                declarations.append("$options: IdentifyMetadataOptionsInput")
                arguments.append("options: $options")
            } else {
                // 旧版把开关平铺在 IdentifyMetadataInput 上。
                for (name, value) in optionValues {
                    variables[name] = value
                    declarations.append("$\(name): Boolean")
                    arguments.append("\(name): $\(name)")
                }
            }
        }

        if let sceneIDs, !sceneIDs.isEmpty,
           (inputFields.isEmpty || inputFields.contains("sceneIDs")) {
            variables["sceneIDs"] = .array(sceneIDs.map { .string($0) })
            declarations.append("$sceneIDs: [ID!]")
            arguments.append("sceneIDs: $sceneIDs")
        }

        if let paths, !paths.isEmpty,
           (inputFields.isEmpty || inputFields.contains("paths")) {
            variables["paths"] = .array(paths.map { .string($0) })
            declarations.append("$paths: [String!]")
            arguments.append("paths: $paths")
        }

        let document = """
            mutation(\(declarations.joined(separator: ", "))) {
              \(mutation)(input: { \(arguments.joined(separator: ", ")) })
            }
            """
        return GraphQLRequest(document: document, variables: variables)
    }

    /// 识别 mutation 返回 Boolean；调用方只关心是否成功，响应体整体忽略。
    private struct IdentifyPayload: Decodable, Sendable {
        init(from decoder: Decoder) throws {}
    }
}
