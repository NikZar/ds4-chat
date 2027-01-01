"""Urls, which depend on the place where they are written.

The site must work from any folder of a server and from the disk, so the links between its files
are relative. The same link is therefore written in one way in index.html and in another in
tags/bread.html. Whoever writes a url asks the place it is for.
"""

import posixpath
import re
from urllib.parse import quote


def is_outside(url):
    """Whether a url written by a person leads out of the site, or is to be left as it is."""
    return url.startswith(("#", "//")) or re.match(r"[A-Za-z][A-Za-z0-9+.-]*:", url) is not None


class Place:
    """A file of the result, where urls are going to be written."""

    def __init__(self, output):
        self.output = output

    def to(self, target):
        """The url that leads from here to another file of the result."""
        folder = posixpath.dirname(self.output)
        return quote(posixpath.relpath("/" + target, "/" + folder))


class Elsewhere:
    """A place that is not in the site, as the reader of a feed: urls are whole, from http on."""

    def __init__(self, address):
        self.address = address

    def to(self, target):
        return f"{self.address}/{quote(target)}"
