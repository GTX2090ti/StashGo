import Foundation

/// 标签详情与分页列表（FindTag / FindTags）。
extension StashAPI {
    func tag(id: String) async throws -> Tag? {
        let document = """
            query FindTag($id: ID!) { findTag(id: $id) { id name } }
            """
        let payload: TagDetailPayload = try await request(
            document,
            variables: ["id": .string(id)]
        )
        return payload.findTag
    }

    /// 标签列表按名称分页。Flutter 的标签页一次性拉全部再本地过滤；
    /// 原生版改成服务端分页 + `q` 搜索，显示的数据一致但首屏更快。
    func findTagsPaged(
        page: Int = 1,
        perPage: Int = 100,
        q: String? = nil,
        sort: String = "name",
        direction: String = "ASC"
    ) async throws -> FindResult<Tag> {
        let document = """
            query FindTags($filter: FindFilterType!) {
              findTags(filter: $filter) { count tags { id name } }
            }
            """
        let payload: TagsPagePayload = try await request(
            document,
            variables: ["filter": .object(
                Self.findFilter(page: page, perPage: perPage, q: q, sort: sort, direction: direction)
            )]
        )
        let result = payload.findTags
        return FindResult(count: result?.count ?? 0, items: result?.tags ?? [])
    }

    private struct TagDetailPayload: Decodable, Sendable {
        let findTag: Tag?
    }

    private struct TagsPagePayload: Decodable, Sendable {
        struct Page: Decodable, Sendable {
            let count: Int?
            let tags: [Tag]?
        }
        let findTags: Page?
    }
}
