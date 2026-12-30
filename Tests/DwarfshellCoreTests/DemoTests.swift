import Foundation
import Testing
@testable import DS4Link

/// The demo goes through the same client as a real Mac.
@MainActor @Suite struct DemoTests {
    struct Refusing: PhoneKeys {
        var sessionKey = Data(), approvalKey = Data()
        func signSession(_: Data) async throws -> Data { Data() }
        func signApproval(_: Data) async throws -> Data { throw LinkError(why: "face") }
    }

    private func start(_ keys: any PhoneKeys = TestKeys()) async throws -> MacClient {
        let t = DemoMac.Texts(mac: "Demo", website: "Website", trip: "Trip", menuChat: "Menu", menuAsked: "a", menuFound: "b", menuTested: "it works now",
                              tideChat: "Tide", tideAsked: "c", tideAnswer: "d", tripChat: "Lisbon", tripAsked: "e", tripAnswer: "f",
                              chatReply: "only a demo", commandReply: "listed", siteReply: "read", declined: "as you wish")
        let c = MacClient(demo: DemoMac(t, tick: .milliseconds(2)), keys: keys)
        c.start()
        try await until { c.status == .connected && c.state.question != nil }
        return c
    }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<500 { if done() { return }; try await Task.sleep(for: .milliseconds(10)) }
        Issue.record("It never happened")
    }

    @Test func aCommandRunsOnlyAfterAYes() async throws {
        let c = try await start(), q = try #require(c.state.question)
        #expect(c.isDemo && c.paired.name == "Demo" && c.state.projects.count == 2 && c.state.chats.count == 3)
        c.open(q.chat)
        try await until { c.isLoaded }
        #expect(c.messages.count == 3)
        try await c.answer(q, allows: true)
        try await until { c.state.active == nil }
        #expect(c.messages.suffix(2).map(\.kind) == [.command, .model] && c.messages.last?.text == "it works now" && c.messages[3].outcome == .finished)
    }

    @Test func withoutFaceIDNothingIsAllowed() async throws {
        let c = try await start(Refusing()), q = try #require(c.state.question)
        await #expect(throws: LinkError.self) { try await c.answer(q, allows: true) }
        #expect(c.state.question == q)
        try await c.answer(q, allows: false)
        c.open(q.chat)
        try await until { c.state.active == nil && c.messages.last?.text == "as you wish" }
        #expect(c.messages.dropLast().last?.outcome == .refused)
    }

    @Test func answersInTurnAndCanBeStopped() async throws {
        let c = try await start(), q = try #require(c.state.question)
        // In the chat of the question it waits. Another chat answers at once, then the question comes back.
        #expect(await c.ask(.init(chat: q.chat, text: "And then?")) == q.chat)
        let new = try #require(await c.ask(.init(chat: nil, text: "Hello")))
        c.open(new)
        try await until { c.messages.last?.text == "only a demo" && c.state.question == q }
        #expect(c.state.waiting.map(\.chat) == [q.chat] && c.state.active == q.chat)
        try await c.answer(q, allows: false)
        try await until { c.state.waiting.isEmpty && c.state.question != nil }
        c.stopReply(q.chat)
        try await until { c.state.active == nil }
        // In a project it asks for a command, then for a site.
        for _ in 0..<2 {
            #expect(await c.ask(.init(chat: q.chat, text: "Again")) == q.chat)
            try await until { c.state.question != nil }
            c.stopReply(q.chat)
            try await until { c.state.active == nil && c.state.question == nil }
        }
        #expect(await c.ask(.init(chat: UUID(), text: "Lost")) == nil)
    }

    @Test func settingsChangeAndStayAfterAPause() async throws {
        let c = try await start()
        c.showSettings(of: "website")
        try await until { c.page != nil }
        #expect(try await c.change(.allow("example.org"), on: #require(c.page)) == nil)
        #expect(c.page?.sites.last?.host == "example.org")
        #expect(try await c.change(.web(.open), on: #require(c.page)) == .refused)
        // Leaving the app closes the connection; coming back finds the same demo.
        c.stop()
        #expect(c.state.question == nil && c.status == .off)
        c.start()
        try await until { c.status == .connected && c.state.question != nil }
        c.showSettings(of: "website")
        try await until { c.page?.sites.last?.host == "example.org" }
    }
}
