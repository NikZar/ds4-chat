import Foundation
import Testing
@testable import DwarfshellCore

/// The line and the drawing of a project say only what the app knows, and are green only when it is true.
@Suite struct IsolationStatusTests {
    @Test func readyOnlyWhenTheAppHasLooked() {
        #expect(IsolationStatus(isLight: false, setup: .ready).place == .ready)
        #expect(IsolationStatus(isLight: false, setup: .ready, vmIsOn: true).tone == .good)
        // Not looked at yet: neither green nor a problem.
        let unknown = IsolationStatus(isLight: false, setup: .unknown, vmIsOn: true)
        #expect(unknown.place == .checking && unknown.tone == .unknown && !unknown.isUp)
        // The measure of the space says the VM is off, the project still looked ready: one of the two is old.
        let stale = IsolationStatus(isLight: false, setup: .ready, vmIsOn: false, web: .chosen, versions: 3, fullest: 0.4)
        #expect(stale.place == .checking && stale.web == nil && stale.versions == nil && stale.fullest == nil)
        // A light project has no VM to be off.
        #expect(IsolationStatus(isLight: true, setup: .ready, vmIsOn: false).place == .ready)
    }

    @Test func everyStateOfThePlaceHasItsTone() {
        let tones: [(WorkshopSetup.State, IsolationStatus.Place, IsolationStatus.Tone)] = [
            (.queued, .waiting, .busy), (.preparing("Installing Workshop"), .preparing("Installing Workshop"), .busy), (.deleting, .deleting, .busy),
            (.off("The virtual machine is off"), .off("The virtual machine is off"), .attention), (.missingVM("No VM"), .missingVM("No VM"), .attention),
        ]
        for (setup, place, tone) in tones {
            let s = IsolationStatus(isLight: false, setup: setup, vmIsOn: true, web: .open, versions: 5, fullest: 0.9)
            #expect(s.place == place && s.tone == tone && !s.isUp, "\(setup)")
            // What is known only with the place on is not drawn as if it were.
            #expect(s.web == nil && s.versions == nil && s.fullest == nil && !s.isOpenToTheWeb && !s.isNearlyFull, "\(setup)")
        }
    }

    @Test func whatStandsAroundAnIsolatedProject() {
        let s = IsolationStatus(isLight: false, setup: .ready, vmIsOn: true, web: .chosen, programs: 2, browserIsOn: true, keys: 1, doors: 2, doorsWaiting: 1,
                                versions: 7, fullest: 0.41, others: 3)
        #expect(s.web == .chosen && s.programs == 2 && s.browserIsOn && s.keys == 1 && s.doors == 2 && s.doorsWaiting == 1)
        #expect(s.versions == 7 && s.fullest == 0.41 && s.others == 3 && s.hasSomethingOn && !s.isOpenToTheWeb && !s.isNearlyFull)
        #expect(IsolationStatus(isLight: false, setup: .ready, web: .open).isOpenToTheWeb)
        #expect(IsolationStatus(isLight: false, setup: .ready, fullest: 0.9).isNearlyFull)
        #expect(!IsolationStatus(isLight: false, setup: .ready).hasSomethingOn)
        // More doors waiting than doors cannot be.
        #expect(IsolationStatus(isLight: false, setup: .ready, doors: 1, doorsWaiting: 4).doorsWaiting == 1)
    }

    @Test func aLightProjectHasNoVMNoKeysAndNoBrowser() {
        let s = IsolationStatus(isLight: true, setup: .ready, vmIsOn: true, web: .open, programs: 1, browserIsOn: true, keys: 2, doors: 1, versions: 4, fullest: 0.9, others: 5)
        #expect(s.isLight && s.isUp && s.web == nil && !s.isOpenToTheWeb && s.keys == 0 && !s.browserIsOn && s.fullest == nil && s.others == 0)
        // Programs, doors and versions it has.
        #expect(s.programs == 1 && s.doors == 1 && s.versions == 4 && s.hasSomethingOn)
        #expect(IsolationStatus(isLight: true, setup: .off("The folder is missing")).tone == .attention)
    }

    @Test func programsStayCountedWhileThePlaceIsNotReady() {
        // The app holds them: if the place looks off while one is on, the line must not hide it.
        #expect(IsolationStatus(isLight: false, setup: .off("off"), programs: 1).programs == 1)
    }
}

@Suite struct IsolationLiveTests {
    private func live(_ activity: ChatEngine.Activity, working: String? = "trip", proposal: ChatEngine.Proposal? = nil, sites: [SiteRequest] = []) -> IsolationLive {
        IsolationLive(project: "trip", working: working, activity: activity, proposal: proposal, siteRequests: sites)
    }
    private func proposal(_ project: String = "trip") -> ChatEngine.Proposal { .init(conversation: UUID(), project: project, command: "ls") }

    @Test func theModelWorksInTheAppAndACommandInThePlace() {
        #expect(live(.idle).isQuiet)
        for a in [ChatEngine.Activity.reading, .thinking, .answering, .compacting] { #expect(live(a).work == .model) }
        #expect(live(.confirming, proposal: proposal()).work == .asking)
        #expect(live(.running, proposal: proposal()).work == .command)
        #expect(live(.running).work == .command)
        #expect(live(.saving).work == .saving)
        #expect(live(.restoring).work == .restoring)
    }

    @Test func aDoorStartsFromTheAppAndAProgramIsNotACommand() {
        var door = proposal()
        door.door = DoorUse(title: "Notion", place: "notion.com", action: "search", arguments: "{}", saysItReads: true)
        #expect(live(.running, proposal: door).work == .door)
        var program = proposal()
        program.session = SessionUse(action: .start, name: "preview", command: "python3 -m http.server")
        #expect(live(.running, proposal: program).work == .program)
        // Adding the browser is work in the place, before any program is on.
        program.addsBrowser = true
        #expect(live(.running, proposal: program).work == .command)
    }

    @Test func nothingMovesForTheWorkOfAnotherProject() {
        #expect(live(.running, working: "other", proposal: proposal("other")).isQuiet)
        #expect(live(.thinking, working: nil).isQuiet)
        // What is asked or run elsewhere says nothing of this project.
        #expect(live(.running, proposal: proposal("other")).work == .command)
    }

    @Test func aSiteIsHeldOnlyForItsOwnProject() {
        let mine = SiteRequest(project: "trip", host: "en.wikipedia.org", level: .read, method: "GET", path: "/"), other = SiteRequest(project: "other", host: "example.com", level: .read, method: "GET", path: "/")
        #expect(live(.running, sites: [other, mine]).asked == "en.wikipedia.org")
        #expect(live(.running, sites: [other]).asked == nil)
        #expect(live(.idle, working: nil, sites: [mine]).asked == "en.wikipedia.org")
    }
}

@MainActor @Suite struct VisitedSitesNewsTests {
    private func access(_ t: Double, _ host: String, _ outcome: String = "allowed") -> WebAccess { WebAccess(t: t, host: host, method: "GET", path: "/", outcome: outcome) }

    @Test func whatWasThereAtTheFirstReadingIsNotNews() {
        let v = VisitedSites()
        v.take([access(10, "a.org"), access(12, "b.org")])
        #expect(v.fresh == nil)
        v.take([access(10, "a.org"), access(12, "b.org")])
        #expect(v.fresh == nil)
        v.take([access(10, "a.org"), access(12, "b.org"), access(15, "c.org", "blocked")])
        #expect(v.fresh?.host == "c.org")
        #expect(v.fresh?.allowed == false)
    }

    @Test func whatWasRefusedSinceTheLastLookIsCounted() {
        let v = VisitedSites()
        // What the first reading finds is the past, refused or not.
        v.take([access(10, "a.org", "no answer")])
        #expect(v.refusedUnseen == 0)
        v.take([access(10, "a.org", "no answer"), access(12, "b.org", "no answer"), access(13, "c.org"), access(14, "d.org", "on the list of dangerous sites")])
        #expect(v.refusedUnseen == 2)
        // The user's own no, their list, and the parts of a page from elsewhere are not news to them.
        v.take([access(10, "a.org", "no answer"), access(12, "b.org", "no answer"), access(13, "c.org"), access(14, "d.org", "on the list of dangerous sites"),
                access(15, "e.org", "denied"), access(16, "f.org", "blocked by the user"), access(17, "g.org", "part of a page")])
        #expect(v.refusedUnseen == 2)
        v.looked()
        #expect(v.refusedUnseen == 0)
        v.take(v.web + [access(20, "h.org", "too many questions")])
        #expect(v.refusedUnseen == 1)
    }

    @Test func anEmptyListThenAnAccessIsNews() {
        let v = VisitedSites()
        v.take([])
        v.take([access(3, "a.org")])
        #expect(v.fresh?.host == "a.org")
    }
}
