"""What the text of a page points to."""

from . import blocks
from .errors import FolioError
from .urls import Place, is_outside


class Linker:
    """Gives the urls for the text of one page, as it is written in one place.

    The place is often the file of the page itself, and not always: the feed has the text too.
    """

    def __init__(self, site, page, place):
        self.site = site
        self.page = page
        self.place = place

    def to_page(self, name, line):
        """The url of a page, and the text for a link that gives none."""
        page = self.find(name, line)
        return self.place.to(page.output), page.title

    def find(self, name, line):
        page = self.site.find(name)
        if page is None:
            raise FolioError(f"there is no page {name!r} to link to", self.page.file, line)
        return page

    def to_address(self, address):
        """The url for an address written in brackets: one inside the site starts from its top."""
        if is_outside(address):
            return address
        return self.place.to(address.lstrip("/"))


class _Recorder(Linker):
    """A linker that also remembers the pages it was asked for."""

    def __init__(self, site, page):
        super().__init__(site, page, Place(page.output))
        self.found = []

    def find(self, name, line):
        page = super().find(name, line)
        self.found.append(page)
        return page


def links_of(site, page):
    """The pages that the text of a page links to, one for each link, as they come."""
    recorder = _Recorder(site, page)
    blocks.render(page.blocks, recorder)
    return recorder.found
