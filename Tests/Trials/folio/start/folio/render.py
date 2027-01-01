"""Filling in a template, and the filters it can use."""

import datetime

from .builtin import TEMPLATES
from .errors import FolioError
from .files import files_under, read_text
from .template import parse_template
from .text import escape, long_date
from .views import View

FOLDER = "templates"
SUFFIX = ".html"


# Filters. Each takes the value and the argument written after its name, or None.

def _need_list(value):
    if not isinstance(value, (list, tuple)):
        raise ValueError("is for lists")
    return value


def _count(value, argument):
    return len(_need_list(value))


def _join(value, argument):
    return (", " if argument is None else argument).join(_text(item) for item in _need_list(value))


def _upper(value, argument):
    return _text(value).upper()


def _lower(value, argument):
    return _text(value).lower()


def _default(value, argument):
    return value if _holds(value) else (argument or "")


def _iso(value, argument):
    if value is None:
        return None
    if not isinstance(value, datetime.date):
        raise ValueError("is for dates")
    return value.isoformat()


FILTERS = {"count": _count, "join": _join, "upper": _upper, "lower": _lower, "default": _default, "iso": _iso}


def _text(value):
    """A value as it is written: nothing for a missing one, and a date in words."""
    if value is None:
        return ""
    if isinstance(value, datetime.date):
        return long_date(value)
    if isinstance(value, (list, tuple)):
        return ", ".join(_text(item) for item in value)
    return str(value)


def _holds(value):
    """Whether `if` takes a value for true: not when it is missing, empty, zero or no."""
    return bool(value)


class Templates:
    """The templates of a site: its own in templates/, and the built-in ones for the rest."""

    def __init__(self, root):
        self.root = root
        self.own = {file[len(FOLDER) + 1:-len(SUFFIX)]: file for file in files_under(root, FOLDER, SUFFIX)}
        self._read = {}

    def nodes(self, name, file=None, line=None):
        """The tree of a template. `file` and `line` say who asked for it."""
        if name not in self._read:
            if name in self.own:
                self._read[name] = parse_template(read_text(self.root, self.own[name]), self.own[name])
            elif name in TEMPLATES:
                self._read[name] = parse_template(TEMPLATES[name], self.file(name))
            else:
                raise FolioError(f"there is no template {name!r}", file, line)
        return self._read[name]

    def file(self, name):
        return self.own.get(name, f"built-in template {name}")

    def fill(self, name, values, file=None, line=None):
        """The text of a template with these values, a dict from the names it can use."""
        nodes = self.nodes(name, file, line)
        out = []
        _Filler(self, name, [name]).write(nodes, values, out)
        return "".join(out)


class _Filler:
    """Writes the nodes of one template. `inside` are the templates being filled in, outermost first."""

    def __init__(self, templates, name, inside):
        self.templates = templates
        self.file = templates.file(name)
        self.inside = inside

    def fail(self, message, line):
        raise FolioError(message, self.file, line)

    def look_up(self, path, values, line):
        """The value a path leads to. A name that does not exist is a mistake, not an empty value."""
        name = path[0]
        if name not in values:
            self.fail(f"there is no {name!r} here; the names are: {', '.join(sorted(values))}", line)
        value = values[name]
        for i, part in enumerate(path[1:], start=1):
            before = ".".join(path[:i])
            if not isinstance(value, View):
                self.fail(f"{before!r} has nothing inside", line)
            if part not in value.shown:
                self.fail(f"{before!r} has no {part!r}; it has: {', '.join(value.shown)}", line)
            value = getattr(value, part)
        return value

    def write(self, nodes, values, out):
        for node in nodes:
            getattr(self, "write_" + node[0])(node, values, out)

    def write_text(self, node, values, out):
        out.append(node[2])

    def write_value(self, node, values, out):
        _, line, path, filters = node
        value = self.look_up(path, values, line)
        raw = False
        for name, argument in filters:
            if name == "raw":
                raw = True
                continue
            if name not in FILTERS:
                self.fail(f"there is no filter {name!r}; the filters are: raw, {', '.join(FILTERS)}", line)
            try:
                value = FILTERS[name](value, argument)
            except ValueError as e:
                self.fail(f"the filter {name!r} {e}", line)
        if isinstance(value, View):
            self.fail(f"{'.'.join(path)!r} is not a text; it has: {', '.join(value.shown)}", line)
        out.append(_text(value) if raw else escape(_text(value)))

    def write_for(self, node, values, out):
        _, line, name, path, inside = node
        items = self.look_up(path, values, line)
        if not isinstance(items, (list, tuple)):
            self.fail(f"{'.'.join(path)!r} is not a list", line)
        for item in items:
            self.write(inside, {**values, name: item}, out)

    def write_if(self, node, values, out):
        _, line, path, negated, yes, no = node
        self.write(yes if _holds(self.look_up(path, values, line)) != negated else no, values, out)

    def write_include(self, node, values, out):
        _, line, name = node
        if name in self.inside:
            self.fail(f"the template {name!r} includes itself", line)
        nodes = self.templates.nodes(name, self.file, line)
        _Filler(self.templates, name, self.inside + [name]).write(nodes, values, out)
