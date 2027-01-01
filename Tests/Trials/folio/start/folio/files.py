"""Reading the files of a site, and writing those of the result.

Nothing is written while the site is being built: an `Output` gathers the files, and writes them
all at the end. So a mistake found half way leaves the folder of the result as it was.
"""

import os

from .errors import FileError, FolioError


def read_text(root, file):
    """The text of a file of the site. `file` is its path from `root`, with slashes."""
    try:
        with open(os.path.join(root, *file.split("/")), encoding="utf-8") as f:
            return f.read()
    except OSError as e:
        raise FileError(f"cannot be read: {e.strerror}", file) from None
    except UnicodeDecodeError:
        raise FileError("is not text", file) from None


def read_bytes(root, file):
    try:
        with open(os.path.join(root, *file.split("/")), "rb") as f:
            return f.read()
    except OSError as e:
        raise FileError(f"cannot be read: {e.strerror}", file) from None


def files_under(root, folder, suffix=""):
    """The files in a folder of the site and in the folders inside it, as paths from `root`, in
    alphabetical order. Those whose name starts with a dot are left out. No folder, no files."""
    found = []
    top = os.path.join(root, folder)
    for path, folders, names in os.walk(top):
        folders[:] = [name for name in folders if not name.startswith(".")]
        for name in names:
            if name.startswith(".") or not name.endswith(suffix):
                continue
            found.append(os.path.relpath(os.path.join(path, name), root).replace(os.sep, "/"))
    return sorted(found)


class Output:
    """The files of the result, by their path from its folder."""

    def __init__(self):
        self.files = {}
        self.sources = {}

    def add(self, path, content, source):
        """One more file. `source` says what it is made from, for the person who reads a mistake."""
        if path in self.files:
            raise FolioError(f"{path} would be written twice: for {self.sources[path]} and for {source}")
        self.files[path] = content.encode("utf-8") if isinstance(content, str) else content
        self.sources[path] = source

    def write(self, folder):
        """Writes every file, and gives how many there are. Other files in the folder are left alone."""
        for path in sorted(self.files):
            target = os.path.join(folder, *path.split("/"))
            try:
                os.makedirs(os.path.dirname(target), exist_ok=True)
                with open(target, "wb") as f:
                    f.write(self.files[path])
            except OSError as e:
                raise FileError(f"cannot write {path}: {e.strerror}") from None
        return len(self.files)
