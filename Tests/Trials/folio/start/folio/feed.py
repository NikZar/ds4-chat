"""The feed of the site, in RSS 2.0."""

from . import blocks
from .links import Linker
from .text import escape, feed_date
from .urls import Elsewhere

FILE = "feed.xml"


def write_feed(site):
    """The text of the feed. The site must have an address: who reads a feed is not on the site."""
    place = Elsewhere(site.config.address)
    out = ['<?xml version="1.0" encoding="utf-8"?>', '<rss version="2.0">', "<channel>"]
    out.append(_element("title", site.config.title))
    out.append(_element("link", place.to("index.html")))
    out.append(_element("description", site.config.title))
    for page in site.feed_pages():
        out.extend(_item(site, page, place))
    out += ["</channel>", "</rss>"]
    return "\n".join(out) + "\n"


def _item(site, page, place):
    """The lines for one page. Its text is HTML, escaped once more as the format wants."""
    url = place.to(page.output)
    lines = ["<item>", _element("title", page.title), _element("link", url), _element("guid", url)]
    lines.append(_element("pubDate", feed_date(page.date)))
    for tag in site.tags_of(page):
        lines.append(_element("category", tag.name))
    lines.append(_element("description", blocks.render(page.blocks, Linker(site, page, place))))
    lines.append("</item>")
    return lines


def _element(name, text):
    return f"<{name}>{escape(text)}</{name}>"
