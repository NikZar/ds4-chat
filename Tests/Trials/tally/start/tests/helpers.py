import io
import os
import tempfile

from tally.cli import main


def run(*argv):
    """The exit code and the text written by one command."""
    out = io.StringIO()
    code = main(list(argv), out=out)
    return code, out.getvalue()


def csv_file(test, text):
    """A file with this text, removed when the test ends."""
    handle, path = tempfile.mkstemp(suffix=".csv")
    with os.fdopen(handle, "w", encoding="utf-8", newline="") as f:
        f.write(text)
    test.addCleanup(os.remove, path)
    return path
