import Foundation
import Testing
@testable import StashGo

/// M8 批量识别：来源包装、选项裁剪、条件字段与 mutation 名。
struct StashAPIIdentifyTests {
    private let options = IdentifyOptions()

    @Test("0.31 的 IdentifySourceInput 把每条来源包进 source")
    func wrapsSources() {
        let call = StashAPI.identifyRequest(
            mutation: "metadataIdentify",
            sources: [.scraper(id: "s1"), .stashBox(endpoint: "https://box.example")],
            options: options,
            sourceFields: ["source"]
        )

        #expect(call.document.contains("metadataIdentify(input: { sources: $sources })"))
        #expect(call.document.contains("$sources: [IdentifySourceInput!]!"))
        #expect(call.variables["sources"] == .array([
            .object(["source": .object(["scraper_id": .string("s1")])]),
            .object(["source": .object(["stash_box_endpoint": .string("https://box.example")])]),
        ]))
    }

    @Test("旧版 IdentifySourceInput 平铺来源字段")
    func flattensSources() {
        let call = StashAPI.identifyRequest(
            mutation: "identify",
            sources: [.scraper(id: "s1")],
            options: options,
            sourceFields: ["scraper_id", "stash_box_endpoint"]
        )

        #expect(call.variables["sources"] == .array([
            .object(["scraper_id": .string("s1")]),
        ]))
    }

    @Test("选项只下发服务端存在的字段，默认值是封面开、organized 关")
    func trimsOptions() {
        let call = StashAPI.identifyRequest(
            mutation: "metadataIdentify",
            sources: [.scraper(id: "s1")],
            options: options,
            optionFields: ["setCoverImage", "skipMultipleMatches"]
        )

        #expect(call.variables["options"] == .object([
            "setCoverImage": .bool(true),
            "skipMultipleMatches": .bool(true),
        ]))
        #expect(call.document.contains("$options: IdentifyMetadataOptionsInput"))
        #expect(!call.document.contains("setOrganized"))
        #expect(!call.document.contains("skipSingleNamePerformers"))
    }

    @Test("Input 没有 options 字段时把开关平铺")
    func flattensOptions() {
        let call = StashAPI.identifyRequest(
            mutation: "identify",
            sources: [.scraper(id: "s1")],
            options: options,
            inputFields: ["sceneIDs"],
            optionFields: ["setCoverImage", "setOrganized"]
        )

        #expect(call.document.contains("$setCoverImage: Boolean"))
        #expect(call.document.contains("setCoverImage: $setCoverImage"))
        #expect(call.variables["setOrganized"] == .bool(false))
        #expect(call.variables["options"] == nil)
    }

    @Test("sceneIDs / paths 仅在 Input 支持且非空时下发")
    func conditionalIDsAndPaths() {
        let supported = StashAPI.identifyRequest(
            mutation: "metadataIdentify",
            sources: [.scraper(id: "s1")],
            options: options,
            sceneIDs: ["11", "22"],
            paths: ["/data/PT"],
            inputFields: ["options", "sceneIDs", "paths"]
        )
        #expect(supported.document.contains("$sceneIDs: [ID!]"))
        #expect(supported.document.contains("$paths: [String!]"))
        #expect(supported.variables["sceneIDs"] == .array([.string("11"), .string("22")]))
        #expect(supported.variables["paths"] == .array([.string("/data/PT")]))

        let unsupported = StashAPI.identifyRequest(
            mutation: "metadataIdentify",
            sources: [.scraper(id: "s1")],
            options: options,
            sceneIDs: ["11"],
            paths: ["/data/PT"],
            inputFields: ["options"]
        )
        #expect(unsupported.variables["sceneIDs"] == nil)
        #expect(unsupported.variables["paths"] == nil)

        let empty = StashAPI.identifyRequest(
            mutation: "metadataIdentify",
            sources: [.scraper(id: "s1")],
            options: options,
            sceneIDs: [],
            paths: [],
            inputFields: ["options", "sceneIDs", "paths"]
        )
        #expect(empty.variables["sceneIDs"] == nil)
        #expect(empty.variables["paths"] == nil)
    }

    @Test("来源选择：勾选即算已选，未加载的列表不产出来源")
    @MainActor
    func sourceSelection() {
        let model = IdentifyModel(api: StashAPI(
            profile: ServerProfile(name: "测试", lanURL: "http://127.0.0.1:9999", wanURL: ""),
            apiKey: "",
            log: NetLog()
        ))
        #expect(model.hasSource == false)
        model.toggleBox("https://box")
        model.toggleScraper("s1")
        // 对齐 Flutter `_hasSource`：勾选集合非空即为 true。
        #expect(model.hasSource)
        // 对齐 Flutter `_buildSources`：按已加载列表过滤，列表为空时不产出任何来源。
        #expect(model.sources.isEmpty)
        model.toggleBox("https://box")
        // s1 仍被勾选，所以仍算已选来源。
        #expect(model.hasSource)
        model.toggleScraper("s1")
        #expect(model.hasSource == false)
        #expect(model.sources.isEmpty)
    }
}
