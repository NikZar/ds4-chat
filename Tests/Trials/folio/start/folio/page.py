"""One page of the site, made from a file in the folder pages/."""

from . import blocks
from .fields import split_page
from .layers import layered
from .text import title_from_name

FOLDER = "pages/"
SUFFIX = ".md"


class Page:
    """A page. `name` is its path inside pages/ without the .md, and is how links call it.

    `fields` are its own on top of the defaults of the site; the properties below give the value
    of each, or what stands for it when it is missing.
    """

    def __init__(self, file, fields, body, body_line):
        self.file = file
        self.name = file[len(FOLDER):-len(SUFFIX)]
        self.fields = fields
        self.body = body
        self.body_line = body_line
        self._blocks = None

    def __repr__(self):
        return f"<Page {self.name}>"

    def _value(self, name, missing=None):
        field = self.fields.get(name)
        return missing if field is None else field.value

    @property
    def title(self):
        return self._value("title") or title_from_name(self.name)

    @property
    def date(self):
        return self._value("date")

    @property
    def tags(self):
        """The tags as they are written."""
        return self._value("tags", [])

    @property
    def authors(self):
        return self._value("authors", [])

    @property
    def template(self):
        return self._value("template", "page")

    @property
    def in_feed(self):
        """Only pages with a date can be in the feed."""
        return self.date is not None and self._value("feed", True)

    @property
    def output(self):
        """The file written for this page."""
        return self.name + ".html"

    @property
    def blocks(self):
        """The body, read into blocks."""
        if self._blocks is None:
            self._blocks = blocks.parse(self.body, self.file, self.body_line)
        return self._blocks


def make_page(file, text, defaults):
    """A page from the text of its file and the fields that every page gets."""
    own, body, line = split_page(text, file)
    return Page(file, layered(defaults, own), body, line)
