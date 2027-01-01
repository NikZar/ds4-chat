"""The whole site: its configuration, its pages in order, and its tags."""

import os

from .config import load_config
from .errors import FileError
from .files import files_under, read_text
from .page import FOLDER, SUFFIX, make_page
from .tags import collect


def newest_first(page):
    """The newest page first, those of the same day by title; pages without a date at the end."""
    if page.date is None:
        return (1, 0, page.title.lower(), page.name)
    return (0, -page.date.toordinal(), page.title.lower(), page.name)


def by_title(page):
    return (page.title.lower(), page.name)


ORDERS = {"newest": newest_first, "title": by_title}


class Site:
    """`pages` are in the order of the site, which is the order of every list of pages."""

    def __init__(self, root, config, pages):
        self.root = root
        self.config = config
        self.pages = sorted(pages, key=ORDERS[config.order])
        self.tags = collect(self.pages)
        self._by_name = {page.name: page for page in self.pages}

    def find(self, name):
        """The page with this name, or None."""
        return self._by_name.get(name)

    def tags_of(self, page):
        """The tags of a page, in the order it gives them."""
        by_name = {tag.name: tag for tag in self.tags}
        return [by_name[name] for name in page.tags]

    def feed_pages(self):
        """The pages of the feed: the newest ones, whatever the order of the site."""
        pages = [page for page in self.pages if page.in_feed]
        return sorted(pages, key=newest_first)[:self.config.feed_items]


def load_site(root):
    """The site in this folder."""
    if not os.path.isdir(os.path.join(root, FOLDER)):
        raise FileError(f"{root} is not a site: it has no folder {FOLDER}")
    config = load_config(root)
    pages = []
    for file in files_under(root, FOLDER.rstrip("/"), SUFFIX):
        pages.append(make_page(file, read_text(root, file), config.defaults))
    return Site(root, config, pages)
