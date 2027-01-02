import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct KeyTests {
    @Test func namesAndValues() {
        for ok in ["OPENAI_API_KEY", "FIGMA_TOKEN"] { #expect(ProjectKey.isValidName(ok)) }
        for bad in ["", "A", "a_key", "PATH", "LD_PRELOAD", "BASH_ENV", "A-B", "A=B", "HTTPS_PROXY", "NODE_OPTIONS"] { #expect(!ProjectKey.isValidName(bad), "\(bad)") }
        #expect(ProjectKey.isValidValue("sk-0123456789"))
        for bad in ["short", "with a space", "line\nnew1234", "èèèèèèèè"] { #expect(!ProjectKey.isValidValue(bad), "\(bad)") }
    }

    /// A key goes in one header, chosen with it. The ones saved before that went in "Authorization", and are read and written as they were.
    @Test func aKeyHasItsHeader() throws {
        let old = try JSONDecoder().decode(ProjectKey.self, from: Data(#"{"name":"A_TOKEN","host":"a.com"}"#.utf8))
        #expect(old.header == "Authorization" && old == ProjectKey(name: "A_TOKEN", host: "a.com"))
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        #expect(String(decoding: try e.encode(old), as: UTF8.self) == #"{"host":"a.com","name":"A_TOKEN"}"#)
        let mine = ProjectKey(name: "A_TOKEN", host: "a.com", header: "X-Api-Key")
        #expect(try JSONDecoder().decode(ProjectKey.self, from: e.encode(mine)) == mine)
        for good in ["Authorization", "X-Api-Key", "api-key", "PRIVATE-TOKEN"] { #expect(ProjectKey.isValidHeader(good), "\(good)") }
        for bad in ["", "Host", "cookie", "Content-Length", "Proxy-Authorization", "Sec-Fetch-Site", "X Api Key", "X-Api-Key:", "Idempotency\nKey", "1abc"] { #expect(!ProjectKey.isValidHeader(bad), "\(bad)") }
    }

    /// The value must not reach the arguments of any process, nor the settings.
    @Test func theValueStaysOut() throws {
        var j = CommandJob("ls", in: "p", limit: 1)
        let k = ProjectKey(name: "FIGMA_TOKEN", host: "api.figma.com")
        j.keys = [KeyGrant(key: k, value: "secret-123456")]
        #expect(!"\(j)".contains("END") && !j.placeholder(k).contains("secret"))
        #expect("\(j.keys[0])" == "FIGMA_TOKEN for api.figma.com")
        var s = ProjectSettings(); s.keys = [k]
        let d = try JSONEncoder().encode(s)
        #expect(!String(decoding: d, as: UTF8.self).contains("secret"))
        #expect(try JSONDecoder().decode(ProjectSettings.self, from: d) == s)
        #expect(try JSONDecoder().decode(ProjectSettings.self, from: Data("{}".utf8)) == ProjectSettings())
    }
}
