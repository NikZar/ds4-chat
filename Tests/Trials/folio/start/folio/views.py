"""What a template sees of the site, of a page and of a tag.

A view is made for one place, the file where the template is going to be written, so that its
urls are right from there. `shown` are the names a template can use, and no others.
"""

from . import blocks
from .feed import FILE as FEED
from .links import Linker
from .tags import INDEX as TAGS_INDEX


class View:
    shown = ()


class SiteView(View):
    """`feed` is empty when the site has none."""

    shown = ("title", "address", "home", "tags", "feed")

    def __init__(self, site, place):
        self.title = site.config.title
        self.address = site.config.address
        self.home = place.to("index.html")
        self.tags = place.to(TAGS_INDEX)
        self.feed = place.to(FEED) if site.config.address else None


class PageView(View):
    shown = ("name", "title", "url", "date", "authors", "tags", "body")

    def __init__(self, site, page, place):
        self._site = site
        self._page = page
        self._place = place
        self.name = page.name
        self.title = page.title
        self.url = place.to(page.output)
        self.date = page.date
        self.authors = page.authors

    @property
    def tags(self):
        return [TagView(self._site, tag, self._place) for tag in self._site.tags_of(self._page)]

    @property
    def body(self):
        """The text of the page as HTML, with the links as they must be in this place."""
        return blocks.render(self._page.blocks, Linker(self._site, self._page, self._place))


class TagView(View):
    shown = ("name", "url", "count", "pages")

    def __init__(self, site, tag, place):
        self._site = site
        self._tag = tag
        self._place = place
        self.name = tag.name
        self.url = place.to(tag.output)
        self.count = len(tag.pages)

    @property
    def pages(self):
        return [PageView(self._site, page, self._place) for page in self._tag.pages]
