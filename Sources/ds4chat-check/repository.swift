import DS4ChatCore
import Foundation

/// A repository on this disk stands in for GitHub: nothing leaves the Mac.
/// It empties its project, so it only ever uses this one.
let repositoryProject = "prova-git"

@MainActor func checkRepository(_ w: Workshop, _ tmp: URL, _ check: @MainActor (String, Bool, String) -> Void) async {
    let p = repositoryProject, origin = tmp.appending(path: "origine.git").path, seed = tmp.appending(path: "seme").path
    func mac(_ s: String) -> String {
        let t = Process(), out = Pipe()
        t.executableURL = URL(filePath: "/bin/bash"); t.arguments = ["-c", s, "x", origin, seed]
        t.standardOutput = out; t.standardError = out
        try? t.run()
        let d = out.fileHandleForReading.readDataToEndOfFile()
        t.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }
    func sh(_ s: String) async -> CommandResult { await w.run(s, in: p, limit: 4000) }
    let empty = "shopt -s dotglob; for f in ./*; do case $f in ./.workshop*) ;; *) sudo rm -rf -- \"$f\";; esac; done"
    let made = mac(#"""
        set -e; export GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a@b.invalid GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a@b.invalid
        git init -q --bare -b principale "$1"; git init -q -b principale "$2"; cd "$2"
        echo uno > uno.txt; echo due > "è due.txt"; mkdir d; echo tre > d/tre; echo ignorato > .gitignore
        git add -A; git commit -qm inizio; git push -q "$1" principale; echo fatto
        """#)
    check("a stand-in for GitHub", made == "fatto\n", made)
    do {
        try await w.prepare(p) { _ in }
        _ = await sh(empty)
        let repo = Repository(workshop: w, folder: tmp.appending(path: "copie"), protocols: "file")
        var link = try await repo.start(RepositoryLink(url: origin), project: p)
        let inside = await sh("git status --short; git remote; git log --oneline | wc -l; cat 'è due.txt'; grep -rl origine.git .git; true")
        check("the code is there, the address is not", inside.output == "1\ndue\n", inside.output)
        do { _ = try await repo.start(link, project: p); check("only an empty project", false, "") } catch { check("only an empty project", true, "\(error)") }
        let none = try await repo.changes(link, project: p)
        check("no changes yet", none.files.isEmpty, "\(none.files)")

        // An agent that tries to run something on the Mac through Git.
        let mark = tmp.appending(path: "eseguito").path
        _ = await sh("""
            echo cambiato > uno.txt; rm d/tre; echo x > ignorato; mkdir -p .github/workflows; echo 'on: push' > .github/workflows/x.yml
            ln -s /etc/passwd link; echo '*.txt diff=male filter=male' > .gitattributes; printf 'riga\\033[31m\\n' > colori
            git config diff.male.textconv 'touch \(mark)'; git config filter.male.clean 'touch \(mark); cat'; git config core.fsmonitor 'touch \(mark); true'
            mkdir -p .git/hooks; printf '#!/bin/sh\\ntouch \(mark)\\n' > .git/hooks/pre-push; chmod +x .git/hooks/pre-push
            """)
        let c = try await repo.changes(link, project: p)
        check("changes are listed", Set(c.files.map(\.path)) == ["uno.txt", "d/tre", ".github/workflows/x.yml", "link", ".gitattributes", "colori"], "\(c.files.map(\.path))")
        check("risky files stand out", Set(c.files.filter(\.needsCare).map(\.path)) == [".github/workflows/x.yml", ".gitattributes"], "")
        check("the text is safe to show", c.patch.contains("+cambiato") && !c.patch.contains("\u{1B}"), "")
        // The files change after the user has looked: what was seen is sent.
        _ = await sh("echo tardi > uno.txt")
        link = try await repo.send(c, message: "Prova d'invio", link, project: p)
        let sent = mac(#"cd "$1"; git show ds4/prova-git:uno.txt; git log -1 --format=%s ds4/prova-git; git rev-parse ds4/prova-git^ principale | uniq | wc -l | tr -d ' '; git branch --format='%(refname:short)' | sort"#)
        check("only what was seen is sent, to its own branch", sent == "cambiato\nProva d'invio\n1\nds4/prova-git\nprincipale\n", sent)
        check("nothing ran on the Mac", !FileManager.default.fileExists(atPath: mark), "")

        do { _ = try await repo.send(c, message: "x", link, project: p); check("old changes are not sent again", false, "") } catch { check("old changes are not sent again", true, "\(error)") }
        // Even without its history.
        _ = await sh("rm -rf .git; git init -q; echo quattro > quattro")
        let again = try await repo.changes(link, project: p)
        link = try await repo.send(again, message: "Secondo", link, project: p)
        let two = mac(#"cd "$1"; git rev-list --count principale..ds4/prova-git; git show ds4/prova-git:uno.txt"#)
        check("a second time, on top of the first", two == "2\ntardi\n", two)
        // As GitHub does when a pull request is merged and its branch deleted.
        _ = mac(#"cd "$1"; git branch -D ds4/prova-git"#)
        _ = await sh("echo sei > sei")
        link = try await repo.send(try await repo.changes(link, project: p), message: "Dopo", link, project: p)
        let after = mac(#"cd "$1"; git log -1 --format=%s ds4/prova-git"#)
        check("a deleted branch is made again", after == "Dopo\n", after)
        _ = mac(#"cd "$2"; git fetch -q "$1" ds4/prova-git; git checkout -q FETCH_HEAD; git -c user.name=b -c user.email=b@c.invalid commit -q --allow-empty -m altri; git push -q "$1" HEAD:ds4/prova-git"#)
        _ = await sh("echo cinque > cinque")
        let third = try await repo.changes(link, project: p)
        do { _ = try await repo.send(third, message: "x", link, project: p); check("someone else's work is not overwritten", false, "") }
        catch { check("someone else's work is not overwritten", mac(#"cd "$1"; git log -1 --format=%s ds4/prova-git"#) == "altri\n", "\(error)") }
        _ = await sh("printf '[submodule \"x\"]\\n\\tpath = x\\n\\turl = -uid\\n' > .gitmodules")
        do { _ = try await repo.changes(link, project: p); check("a malicious submodule is refused", false, "") } catch { check("a malicious submodule is refused", true, "\(error)") }
        // The real way, over HTTPS, from a tiny public repository. Nothing is sent.
        _ = await sh(empty)
        let hello = try await Repository(workshop: w, folder: tmp.appending(path: "vero")).start(RepositoryLink(url: "https://github.com/octocat/Hello-World"), project: p)
        let real = await sh("ls README && git remote")
        check("a real clone from GitHub", hello.branch == "master" && real.output == "README\n", real.output)
    } catch { check("repository", false, "\(error)") }
    _ = await sh(empty)
}
