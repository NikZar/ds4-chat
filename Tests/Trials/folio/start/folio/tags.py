"""The tags of the site, gathered from its pages."""

from .errors import FolioError
from .text import slug

FOLDER = "tags/"
INDEX = FOLDER + "index.html"


class Tag:
    """A tag and the pages that have it, in the order of the site."""

    def __init__(self, name):
        self.name = name
        self.slug = slug(name)
        self.pages = []

    def __repr__(self):
        return f"<Tag {self.name}: {len(self.pages)}>"

    @property
    def output(self):
        """The file written for this tag."""
        return f"{FOLDER}{self.slug}.html"


def collect(pages):
    """The tags of these pages, in alphabetical order. A page counts once for each of its tags."""
    found = {}
    for page in pages:
        for name in page.tags:
            tag = found.get(name)
            if tag is None:
                tag = found[name] = Tag(name)
                if tag.slug == "":
                    field = page.fields["tags"]
                    raise FolioError(f"the tag {name!r} has no letter or digit for its address", field.file, field.line)
            if page not in tag.pages:
                tag.pages.append(page)
    return sorted(found.values(), key=lambda tag: (tag.name.lower(), tag.name))
