import SwiftUI
import Testing
@testable import DwarfshellCore
@testable import DwarfshellMac

/// The card under the drawing tells what happens with an icon and a colour.
@MainActor @Suite struct IsolationCardTests {
    private let all: [IsolationLive.Work] = [.model, .asking, .command, .program, .door, .saving, .restoring]

    /// The same colours as the lines that run in the drawing, which take them from the app's icon.
    @Test func theEdgeHasTheColourOfTheLine() throws {
        func near(_ hex: String, _ color: Color) throws -> Bool {
            let a = try #require(Color(hex: hex)).resolve(in: EnvironmentValues()), b = color.resolve(in: EnvironmentValues())
            return abs(a.red - b.red) < 0.02 && abs(a.green - b.green) < 0.02 && abs(a.blue - b.blue) < 0.02
        }
        for work in all {
            let color: Color = switch work { case .model: .iconModel; case .asking: .iconWaiting; default: .iconCommand }
            #expect(try near(work.hex, color))
        }
        #expect(try near(IsolationLive.waiting, .iconWaiting))
    }

    @Test func everyWorkHasItsIcon() {
        #expect(all.allSatisfy { IsolationLive(work: $0).icon(while: .running) != nil })
        let model = [ChatEngine.Activity.reading, .thinking, .answering, .compacting].map { IsolationLive(work: .model).icon(while: $0) }
        #expect(Set(model).count == 4)
        // A site that waits for an answer comes before the command that wants it.
        #expect(IsolationLive(work: .command, asked: "example.org").icon(while: .running) == .globe)
        #expect(IsolationLive().icon(while: .idle) == nil)
    }
}
