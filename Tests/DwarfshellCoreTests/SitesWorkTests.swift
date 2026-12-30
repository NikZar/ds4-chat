import Foundation
import Testing
@testable import DwarfshellCore
@testable import DwarfshellMac

/// The work behind the "Sites" tab, on a light project: its sites are kept on the Mac, so no VM is needed.
@Suite @MainActor struct SitesWorkTests {
    private func web() throws -> ProjectWeb {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sites \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return ProjectWeb(places: Places.light(RealPath.of(folder)!), project: "p")
    }

    @Test(.timeLimit(.minutes(1))) func theUserAllowsBlocksAndRemoves() async throws {
        let web = try web(), work = SitesWork()
        #expect(work.rules == nil)
        await work.reload(web)
        #expect(work.rules?.sites.isEmpty == true && work.rules?.blocked.isEmpty == true && work.problem == nil)

        work.new = "https://Example.com/some/page"
        work.add(web)
        #expect(work.busy)
        // One change at a time: a second click while the first works does nothing.
        work.new = "other.example"
        work.add(web)
        await work.finished?.value
        #expect(work.rules?.sites.map(\.host) == ["example.com"] && work.new.isEmpty && !work.busy && work.problem == nil)
        #expect(try await web.rules() == work.rules)

        // Already there: the field empties and nothing is asked.
        work.new = "example.com"
        work.add(web)
        #expect(work.new.isEmpty && !work.busy)

        work.new = "not a name"
        work.add(web)
        #expect(work.problem != nil && !work.busy && work.new == "not a name")

        work.new = "evil.example"
        work.block(web)
        await work.finished?.value
        #expect(work.rules?.blocked == ["evil.example"] && work.problem == nil)
        work.new = "evil.example"
        work.add(web)
        await work.finished?.value
        #expect(work.problem == String(localized: "You have blocked this site: unblock it first") && work.rules?.sites.map(\.host) == ["example.com"])
        // What failed stays written, for the user to correct.
        #expect(work.new == "evil.example")

        work.unblock("evil.example", web)
        await work.finished?.value
        #expect(work.rules?.blocked.isEmpty == true && work.problem == nil)
        work.set("example.com", nil, web)
        await work.finished?.value
        #expect(work.rules?.sites.isEmpty == true)
    }

    @Test(.timeLimit(.minutes(1))) func whatCannotBeReadIsSaidOnlyWhenNothingIsShown() async throws {
        // A project of the VM, which here does not exist.
        let light = try web(), missing = ProjectWeb(places: light.places, project: "elsewhere"), work = SitesWork()
        await work.reload(missing)
        #expect(work.rules == nil && work.problem != nil)
        await work.reload(light)
        #expect(work.rules != nil && work.problem == nil)
        // With a list on screen, a reading that fails is silent: the next one will do.
        await work.reload(missing)
        #expect(work.rules != nil && work.problem == nil)
    }

    @Test(.timeLimit(.minutes(1))) func theVisitedSitesSayWhenTheyCannotBeRead() async throws {
        let light = try web(), visited = VisitedSites()
        await visited.read("p", in: light.places)
        #expect(visited.web.isEmpty && visited.problem == nil)
        await visited.read("elsewhere", in: light.places)
        #expect(visited.problem != nil)
        await visited.read("p", in: light.places)
        #expect(visited.problem == nil)
    }
}
