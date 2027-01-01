"""The command line:  python3 -m folio COMMAND SRC [options]

    build   makes the site in SRC, and writes it in OUT
    list    the pages, one a line: date, name and title
    show    the fields of one page, one a line: name and value
    tags    the tags, one a line: name and how many pages have it
    links   the links between pages, one a line: the page it is in and the page it leads to
"""

import argparse
import sys

from . import __version__
from .build import build_site
from .errors import FolioError
from .links import links_of
from .site import load_site
from .text import plural


def _common(parser):
    parser.add_argument("src", metavar="SRC", help="the folder of the site, with pages/ inside")


def build_parser():
    parser = argparse.ArgumentParser(prog="folio", description="A small builder of static sites.")
    parser.add_argument("--version", action="version", version=f"folio {__version__}")
    commands = parser.add_subparsers(dest="command", required=True, metavar="COMMAND")

    p = commands.add_parser("build", help="make the site and write it in a folder")
    _common(p)
    p.add_argument("out", metavar="OUT", help="the folder to write in, made when it is not there")

    p = commands.add_parser("list", help="the pages, in the order of the site")
    _common(p)

    p = commands.add_parser("show", help="the fields of one page")
    _common(p)
    p.add_argument("name", metavar="NAME", help="the name of the page, as in links")

    p = commands.add_parser("tags", help="the tags, and how many pages have each")
    _common(p)

    p = commands.add_parser("links", help="the links between pages")
    _common(p)
    return parser


def _row(*cells):
    """One line of a list: the cells with a tab between them."""
    return "\t".join(str(cell) for cell in cells) + "\n"


def run_build(site, args, out):
    count = build_site(site).write(args.out)
    out.write(f"{plural(count, 'file')} written in {args.out}\n")


def run_list(site, args, out):
    for page in site.pages:
        out.write(_row(page.date.isoformat() if page.date else "-", page.name, page.title))


def run_show(site, args, out):
    page = site.find(args.name)
    if page is None:
        raise FolioError(f"there is no page {args.name!r}")
    out.write(_row("file", page.file))
    out.write(_row("title", page.title))
    out.write(_row("date", page.date.isoformat() if page.date else "-"))
    out.write(_row("tags", ", ".join(tag.name for tag in site.tags_of(page)) or "-"))
    out.write(_row("authors", ", ".join(page.authors) or "-"))
    out.write(_row("template", page.template))


def run_tags(site, args, out):
    for tag in site.tags:
        out.write(_row(tag.name, len(tag.pages)))


def run_links(site, args, out):
    for page in site.pages:
        for target in links_of(site, page):
            out.write(_row(page.name, target.name))


COMMANDS = {
    "build": run_build,
    "list": run_list,
    "show": run_show,
    "tags": run_tags,
    "links": run_links,
}


def main(argv=None, out=None):
    out = out or sys.stdout
    args = build_parser().parse_args(argv)
    try:
        COMMANDS[args.command](load_site(args.src), args, out)
    except FolioError as e:
        print(f"folio: {e}", file=sys.stderr)
        return e.exit_code
    return 0
