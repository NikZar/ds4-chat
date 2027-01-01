import contextlib
import io
import os
import shutil
import tempfile

from folio.cli import main


def run(*argv):
    """The exit code, the text written and the mistake told by one command."""
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stderr(err):
        code = main(list(argv), out=out)
    return code, out.getvalue(), err.getvalue()


def folder(test, files=None):
    """A folder with these files, a dict from path to text, removed when the test ends."""
    root = tempfile.mkdtemp(prefix="folio-test-")
    test.addCleanup(shutil.rmtree, root)
    for path, text in (files or {}).items():
        target = os.path.join(root, *path.split("/"))
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "w", encoding="utf-8") as f:
            f.write(text)
    return root


def page(text="", **fields):
    """The text of a page with these fields at its top."""
    return "---\n" + "".join(f"{name}: {value}\n" for name, value in fields.items()) + "---\n" + text


def read(root, path):
    with open(os.path.join(root, *path.split("/")), encoding="utf-8") as f:
        return f.read()


def build(test, files):
    """The folder of the result of building a site made of these files."""
    out = folder(test)
    code, _, err = run("build", folder(test, files), out)
    test.assertEqual((code, err), (0, ""))
    return out


def files_in(root):
    found = []
    for path, _, names in os.walk(root):
        found += [os.path.relpath(os.path.join(path, name), root).replace(os.sep, "/") for name in names]
    return sorted(found)
