"""The file folio.conf, at the top of the folder of a site.

    title = A small kitchen
    address = https://example.org/kitchen

    [defaults]
    authors = The editors

First the options of the site, then the fields given to every page. Empty lines and those that
start with # are left out.
"""

import os
import re

from .errors import FolioError
from .fields import read_field
from .files import read_text

FILE = "folio.conf"

_LINE = re.compile(r"([A-Za-z_]+)\s*=\s*(.*)\Z")


def _text(value):
    return value


def _address(value):
    if not re.match(r"https?://[^\s/]", value):
        raise ValueError("an address starts with http:// or https://")
    return value.rstrip("/")


def _count(value):
    if not re.match(r"[0-9]+\Z", value) or int(value) == 0:
        raise ValueError("write a whole number, 1 or more")
    return int(value)


def _order(value):
    if value not in ("newest", "title"):
        raise ValueError("write newest or title")
    return value


# The options of a site: how the value of each is read, and what it is when it is not given.
OPTIONS = {
    "title": (_text, "Untitled"),
    "address": (_address, None),
    "order": (_order, "newest"),
    "feed_items": (_count, 10),
}


class Config:
    """The options as attributes, and `defaults`, the fields for every page by their name."""

    def __init__(self, options=None, defaults=None):
        for name, (_, value) in OPTIONS.items():
            setattr(self, name, value)
        for name, value in (options or {}).items():
            setattr(self, name, value)
        self.defaults = defaults or {}


def parse_config(text):
    """The configuration written in this text."""
    options, defaults = {}, {}
    section = None
    for number, line in enumerate(text.split("\n"), start=1):
        line = line.strip()
        if line == "" or line.startswith("#"):
            continue
        if line.startswith("["):
            if line != "[defaults]":
                raise FolioError(f"there is no section {line}; the only one is [defaults]", FILE, number)
            section = "defaults"
            continue
        m = _LINE.match(line)
        if not m:
            raise FolioError("an option is written  name = value", FILE, number)
        name, value = m.group(1), m.group(2).strip()
        if name in (defaults if section else options):
            raise FolioError(f"{name!r} is given twice", FILE, number)
        if section:
            defaults[name] = read_field(name, value, FILE, number)
        else:
            options[name] = _read_option(name, value, number)
    return Config(options, defaults)


def _read_option(name, text, line):
    if name not in OPTIONS:
        raise FolioError(f"there is no option {name!r}; the options are: {', '.join(OPTIONS)}", FILE, line)
    if text == "":
        raise FolioError(f"the option {name!r} has no value", FILE, line)
    try:
        return OPTIONS[name][0](text)
    except ValueError as e:
        raise FolioError(f"{name}: {e}", FILE, line) from None


def load_config(root):
    """The configuration of the site in this folder. A site can do without the file."""
    if not os.path.exists(os.path.join(root, FILE)):
        return Config()
    return parse_config(read_text(root, FILE))
