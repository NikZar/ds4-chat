import Foundation

/// The small programs the app writes itself and runs inside a workshop, where the agent
/// runs. Each is text for a shell of the VM: kept here, by name, so that what crosses
/// into the VM can be read in one place. The larger ones are files of their own in
/// `workshop/`, and those that prepare a project have a version there.
enum AgentScript {
    /// A command of the agent travels on stdin and becomes text only for the Bash inside the workshop.
    static let runCommand = #"""
        c=$(cat); exec bash -lc "$c" </dev/null 2>&1
        """#

    /// The folders to read arrive on stdin, each ended by a zero. Answers "d" and a folder, then "i", its kind, size and name for each item in it.
    static let listFiles = #"""
        cd /project || exit 1
        while IFS= read -r -d '' d; do
          [ -d "$d" ] && [ ! -L "$d" ] || continue
          printf 'd\0%s\0' "$d"
          find "$d" -mindepth 1 -maxdepth 1 \( -type f -o -type d \) ! -name '.ds4-import.*' -printf 'i\0%y %s %f\0' 2>/dev/null
        done; exit 0
        """#

    /// Unpacks what the Mac sends into the project. "$1" is 1 when what has the same name may be replaced: otherwise it says
    /// which names are taken, ends with 17 and changes nothing. macOS often stores "è" as two characters. Linux compares
    /// names byte by byte, so the agent would not find the file by typing its name: the names are put together first.
    static let unpackFiles = #"""
        set -e; shopt -s dotglob nullglob; cd /project
        t=$(mktemp -d ./.ds4-import.XXXXXX); trap 'rm -rf -- "$t"' EXIT
        tar -x -f - -C "$t" --no-same-owner --warning=no-unknown-keyword
        python3 -I -c '
        import os, sys, unicodedata
        for d, folders, files in os.walk(sys.argv[1], topdown=False):
            for n in folders + files:
                m = os.path.join(d, unicodedata.normalize("NFC", n))
                if not os.path.lexists(m): os.rename(os.path.join(d, n), m)
        ' "$t"
        clash=
        for f in "$t"/*; do n=${f##*/}; if [ -e "./$n" ] || [ -L "./$n" ]; then clash=1; [ "$1" = 1 ] || printf '%s\0' "$n"; fi; done
        if [ -n "$clash" ] && [ "$1" != 1 ]; then exit 17; fi
        for f in "$t"/*; do n=${f##*/}; rm -rf -- "./$n"; mv -T -- "$f" "./$n"; done
        """#

    /// Keeps what arrives on stdin as "received/$1-N.$2" and says the N it chose. Run where the agent runs,
    /// so that a link left there by the agent leads nowhere it could not go by itself. Used in both places of a project.
    static let receiveFile = #"""
        set -eu; [ -d received ] || mkdir received
        n=1; while [ -e "received/$1-$n.$2" ] || [ -L "received/$1-$n.$2" ]; do n=$((n + 1)); [ $n -lt 10000 ] || exit 1; done
        cat > "received/$1-$n.$2" || { rm -f "received/$1-$n.$2"; exit 1; }
        echo "$n"
        """#

    /// Packs the items whose names arrive on stdin, each ended by a zero.
    static let packFiles = #"""
        cd /project && exec tar -c -f - --format=gnu --hard-dereference --null --verbatim-files-from --files-from=-
        """#

    /// The bytes of the file "$1", if it is a plain file inside the project and not larger than "$2". 3: it is not such a file. 4: too large.
    static let readFile = #"""
        cd /project || exit 1
        root=$(realpath -e .) && real=$(realpath -e -- "./$1") || exit 3
        [ -f "$real" ] && [ ! -L "./$1" ] || exit 3
        case "$real" in "$root"/*) ;; *) exit 3;; esac
        [ "$(stat -c %s -- "$real")" -le "$2" ] || exit 4
        exec cat -- "$real"
        """#

    /// Puts the branch "$1" of the bundle on stdin into the project. 18: the project is not empty. 19: the repository has names reserved here.
    static let unpackRepository = #"""
        set -e; shopt -s dotglob nullglob; cd /project
        for f in ./*; do case $f in ./.workshop|./.workshop.lock) ;; *) exit 18 ;; esac; done
        t=$(mktemp -d ./.ds4-import.XXXXXX); trap 'rm -rf -- "$t"' EXIT
        cat > "$t/in.bundle"
        git clone -q -b "$1" "$t/in.bundle" "$t/r"
        [ ! -e "$t/r/.workshop" ] && [ ! -e "$t/r/.workshop.lock" ] || exit 19
        cd "$t/r"; git remote remove origin
        printf '%s\n' /.workshop /.workshop.lock '/.ds4-*' >> .git/info/exclude
        git config user.name 'DS4 Agent'; git config user.email agent@ds4.invalid
        cd /project; for f in "$t/r"/*; do mv -T -- "$f" "./${f##*/}"; done
        """#

    /// Bundles the files as they are now, committed or not, without touching the index or the branch of the agent. "$1" is what the Mac already has.
    static let packChanges = #"""
        set -e; cd /project; d=$(mktemp -d /tmp/ds4-index.XXXXXX); trap 'rm -rf "$d"' EXIT; export GIT_INDEX_FILE=$d/index
        printf '%s\n' /.workshop /.workshop.lock '/.ds4-*' > "$d/excluded"
        git -c core.excludesFile="$d/excluded" -c advice.addEmbeddedRepo=false add -A
        export GIT_AUTHOR_NAME=ds4 GIT_AUTHOR_EMAIL=agent@ds4.invalid GIT_COMMITTER_NAME=ds4 GIT_COMMITTER_EMAIL=agent@ds4.invalid
        c=$(git commit-tree "$(git write-tree)" -m ds4 </dev/null)
        git update-ref refs/ds4/outgoing "$c"
        old=; if git cat-file -e "$1^{commit}" 2>/dev/null; then old="^$1"; fi
        git bundle create -q - refs/ds4/outgoing $old
        """#

    /// Which version of the browser the workshop has, or "none".
    static let browserVersion = #"""
        cat /opt/ds4-browser/ds4-version 2>/dev/null || echo none
        """#

    /// Replaces the commands of the browser with those on stdin. 9: the workshop has no browser.
    static let replaceBrowserCommands = #"""
        [ -x /opt/ds4-browser/chrome-headless-shell ] || exit 9; cat > /usr/local/bin/browser.new && chmod 755 /usr/local/bin/browser.new && mv /usr/local/bin/browser.new /usr/local/bin/browser
        """#

    /// Every one, by name: the tests keep their text, so that none changes without being seen.
    static let all: [(name: String, text: String)] = [
        ("runCommand", runCommand),
        ("listFiles", listFiles),
        ("unpackFiles", unpackFiles),
        ("receiveFile", receiveFile),
        ("packFiles", packFiles),
        ("readFile", readFile),
        ("unpackRepository", unpackRepository),
        ("packChanges", packChanges),
        ("browserVersion", browserVersion),
        ("replaceBrowserCommands", replaceBrowserCommands),
    ]
}
