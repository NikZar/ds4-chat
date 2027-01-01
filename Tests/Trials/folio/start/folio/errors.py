"""The errors a person can cause. Each is shown as one line, without a traceback.

A mistake in the site says where it is: the file, as a path from the folder of the site, and the
line when one line is to blame.
"""


class FolioError(Exception):
    """Something wrong in the site: a field, a link, a template, two things with the same name."""

    exit_code = 2

    def __init__(self, message, file=None, line=None):
        super().__init__(message)
        self.message = message
        self.file = file
        self.line = line

    def __str__(self):
        where = ""
        if self.file is not None:
            where = f"{self.file}: " if self.line is None else f"{self.file}:{self.line}: "
        return where + self.message


class FileError(FolioError):
    """A file or a folder that cannot be read or written."""

    exit_code = 3
