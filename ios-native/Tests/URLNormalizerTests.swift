import Foundation
import Testing
@testable import StashGo

struct URLNormalizerTests {
    @Test("补协议 + 去尾斜杠")
    func addsSchemeAndTrimsSlash() {
        #expect(URLNormalizer.base("192.168.2.180:9999/") == "http://192.168.2.180:9999")
        #expect(URLNormalizer.base("  example.com/stash//  ") == "http://example.com/stash")
    }

    @Test("已有协议不被改写，https 保持")
    func keepsExistingScheme() {
        #expect(URLNormalizer.base("https://example.com/stash/") == "https://example.com/stash")
        #expect(URLNormalizer.base("HTTP://NAS:9999") == "HTTP://NAS:9999")
    }

    @Test("空输入返回空串，不造出 http://")
    func emptyStaysEmpty() {
        #expect(URLNormalizer.base("   ") == "")
        #expect(URLNormalizer.base("/") == "")
    }

    @Test("端点保留路径前缀")
    func endpointKeepsPathPrefix() {
        let url = URLNormalizer.graphQLEndpoint("nas:9999/stash")
        #expect(url?.absoluteString == "http://nas:9999/stash/graphql")
    }

    @Test("展示用主机去掉路径")
    func displayHostDropsPath() {
        #expect(URLNormalizer.displayHost("http://nas:9999/stash") == "nas:9999")
        #expect(URLNormalizer.displayHost("https://stash.example.com") == "stash.example.com")
    }
}

struct ServerProfileTests {
    @Test("只填内网时首选内网槽位")
    func prefersLanWhenOnlyLan() {
        let profile = ServerProfile(name: "家", lanURL: "192.168.2.180:9999")
        #expect(profile.preferredSlot == .lan)
        #expect(profile.endpoints.count == 1)
    }

    @Test("两地址并存，外网也能作为回退")
    func bothSlotsAvailable() {
        let profile = ServerProfile(
            name: "家",
            lanURL: "192.168.2.180:9999",
            wanURL: "https://stash.example.com"
        )
        #expect(profile.endpoints[.lan]?.absoluteString == "http://192.168.2.180:9999/graphql")
        #expect(profile.endpoints[.wan]?.absoluteString == "https://stash.example.com/graphql")
    }

    @Test("Keychain account 由 UUID 派生，可复现")
    func keychainAccountIsStable() {
        let id = UUID(uuidString: "11111111-2222-3333-4444-555555555555")!
        let profile = ServerProfile(id: id, name: "x", lanURL: "a")
        #expect(profile.keychainAccount == "profile.11111111-2222-3333-4444-555555555555")
    }
}
