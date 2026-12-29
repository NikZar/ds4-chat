import Foundation
import Testing
@testable import DS4ChatCore

@Suite struct KeyTests {
    @Test func namesAndValues() {
        for ok in ["OPENAI_API_KEY", "FIGMA_TOKEN"] { #expect(ProjectKey.isValidName(ok)) }
        for bad in ["", "A", "a_key", "PATH", "LD_PRELOAD", "BASH_ENV", "A-B", "A=B", "HTTPS_PROXY", "NODE_OPTIONS"] { #expect(!ProjectKey.isValidName(bad), "\(bad)") }
        #expect(ProjectKey.isValidValue("sk-0123456789"))
        for bad in ["corta", "con spazio dentro", "riga\nnuova12", "èèèèèèèè"] { #expect(!ProjectKey.isValidValue(bad), "\(bad)") }
    }

    /// The value must not reach the arguments of any process, nor the settings.
    @Test func theValueStaysOut() throws {
        var j = CommandJob("ls", in: "p", limit: 1)
        let k = ProjectKey(name: "FIGMA_TOKEN", host: "api.figma.com")
        j.keys = [KeyGrant(key: k, value: "segreto-123456")]
        #expect(!"\(j)".contains("FINE") && !j.placeholder(k).contains("segreto"))
        #expect("\(j.keys[0])" == "FIGMA_TOKEN for api.figma.com")
        var s = ProjectSettings(); s.keys = [k]
        let d = try JSONEncoder().encode(s)
        #expect(!String(decoding: d, as: UTF8.self).contains("segreto"))
        #expect(try JSONDecoder().decode(ProjectSettings.self, from: d) == s)
        #expect(try JSONDecoder().decode(ProjectSettings.self, from: Data("{}".utf8)) == ProjectSettings())
    }
}
