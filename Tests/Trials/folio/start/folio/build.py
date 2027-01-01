"""Building the site: every file of the result, from the pages, the templates and static/."""

from .feed import FILE as FEED
from .feed import write_feed
from .files import Output, files_under, read_bytes
from .render import Templates
from .tags import INDEX as TAGS_INDEX
from .urls import Place
from .views import PageView, SiteView, TagView

INDEX = "index.html"
STATIC = "static"


def build_site(site):
    """The files of the result, not written yet."""
    output = Output()
    templates = Templates(site.root)
    _pages(site, templates, output)
    _index(site, templates, output)
    _tags(site, templates, output)
    if site.config.address:
        output.add(FEED, write_feed(site), "the feed")
    for file in files_under(site.root, STATIC):
        output.add(file[len(STATIC) + 1:], read_bytes(site.root, file), file)
    return output


def _pages(site, templates, output):
    for page in site.pages:
        place = Place(page.output)
        field = page.fields.get("template")
        asked = (field.file, field.line) if field else (page.file, None)
        values = {"site": SiteView(site, place), "page": PageView(site, page, place), "heading": page.title}
        output.add(page.output, templates.fill(page.template, values, *asked), page.file)


def _index(site, templates, output):
    place = Place(INDEX)
    values = {
        "site": SiteView(site, place),
        "pages": [PageView(site, page, place) for page in site.pages],
        "heading": site.config.title,
    }
    output.add(INDEX, templates.fill("index", values), "the index")


def _tags(site, templates, output):
    """One file for each tag, and the list of all of them."""
    for tag in site.tags:
        place = Place(tag.output)
        view = TagView(site, tag, place)
        values = {"site": SiteView(site, place), "tag": view, "pages": view.pages, "heading": tag.name}
        output.add(tag.output, templates.fill("tag", values), f"the tag {tag.name!r}")
    place = Place(TAGS_INDEX)
    values = {
        "site": SiteView(site, place),
        "tags": [TagView(site, tag, place) for tag in site.tags],
        "heading": "Tags",
    }
    output.add(TAGS_INDEX, templates.fill("tags", values), "the list of the tags")
