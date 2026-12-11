import Foundation
import Testing
@testable import StashGo

struct JSONValueTests {
    private func encoded(_ value: JSONValue) throws -> String {
        let data = try JSONEncoder().encode(value)
        return String(decoding: data, as: UTF8.self)
    }

    @Test("标量编码为裸值")
    func scalars() throws {
        #expect(try encoded(.string("abc")) == "\"abc\"")
        #expect(try encoded(.int(7)) == "7")
        #expect(try encoded(.bool(true)) == "true")
        #expect(try encoded(.null) == "null")
    }

    @Test("嵌套对象与数组保持结构")
    func nested() throws {
        let value = JSONValue.object([
            "ids": .array([.string("1"), .string("2")]),
            "filter": .object(["per_page": .int(20)])
        ])
        let data = try JSONEncoder().encode(value)
        let object = try #require(
            try JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        #expect((object["ids"] as? [String]) == ["1", "2"])
        #expect((object["filter"] as? [String: Int])?["per_page"] == 20)
    }

    @Test("字面量语法可直接构造变量表")
    func literals() throws {
        let variables: [String: JSONValue] = ["id": "42", "deep": ["a": 1]]
        #expect(variables["id"] == .string("42"))
        #expect(variables["deep"] == .object(["a": .int(1)]))
    }
}
