import Foundation
import Testing
@testable import DwarfshellCore

@Suite struct RepositoryTests {
    @Test func addresses() {
        for ok in ["https://github.com/a/b", "https://github.com/a/b.git", "git@github.com:a/b.git", "ssh://git@host.com/a/b"] {
            #expect(Repository.problem(with: ok) == nil, "\(ok)")
        }
        for bad in ["", "/tmp/x", "file:///tmp/x", "ext::sh -c id", "http://a.com/b", "-uhttps://a.com/b", "https://token@github.com/a/b",
                    "https://u:p@github.com/a/b", "https://github.com", "https://a.com/b c", "git@-oProxy:a"] {
            #expect(Repository.problem(with: bad) != nil, "\(bad)")
        }
    }

    @Test func pullRequestPage() {
        var l = RepositoryLink(url: "git@github.com:a/b.git"); l.branch = "main"
        #expect(Repository.page(for: l, project: "site")?.absoluteString == "https://github.com/a/b/compare/main...ds4/site?expand=1")
        l.url = "https://gitlab.com/a/b"
        #expect(Repository.page(for: l, project: "site") == nil)
    }

    @Test func someFilesNeedCare() {
        for p in [".github/workflows/x.yml", "a/.gitattributes", ".gitmodules"] { #expect(ChangedFile(path: p).needsCare) }
        #expect(!ChangedFile(path: "src/index.html").needsCare)
    }
}
