import Foundation
import Testing
@testable import DwarfshellCore

/// The programs the app runs inside a workshop are text in the app. `Tests/Pinned/scripts/agent.txt`
/// keeps them, so that a change to one of them is seen and tried in a real VM, never made by the way.
@Test func theScriptsRunInTheWorkshopAreTheOnesKept() throws {
    #expect(Set(AgentScript.all.map(\.name)).count == AgentScript.all.count)
    try Pinned.check(AgentScript.all.map { "== \($0.name)\n\($0.text)\n" }.joined(separator: "\n"), "scripts/agent.txt")
}

/// Only that Bash can read each one: what they do is tried in a real VM, with `dwarfshell-check`.
@Test func theShellOfTheAgentTakesEachScript() async throws {
    for (name, text) in AgentScript.all {
        let r = await Subprocess("/bin/bash", ["-n", "-c", text]).finish(within: .seconds(10))
        #expect(r.status == 0, "\(name): \(r.output)")
    }
}
