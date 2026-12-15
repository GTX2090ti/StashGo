import Foundation

/// 一次 GraphQL 调用的「文档 + 变量」。
///
/// 任务类操作（扫描 / 生成 / 自动打标签）要按服务端实际支持的能力动态拼文档
/// （只下发开启的开关、mutation 名随版本变化），把拼装结果抽成纯值类型，
/// 数据层只负责发送，测试可以直接断言拼出来的文档与变量。
struct GraphQLRequest: Sendable, Equatable {
    let document: String
    let variables: [String: JSONValue]

    init(document: String, variables: [String: JSONValue] = [:]) {
        self.document = document
        self.variables = variables
    }
}
