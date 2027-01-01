"""The fields of a page: what is written between the two lines `---` at its top.

Each field has a kind, that says how its value is read. The section [defaults] of folio.conf is
made of the same fields.
"""

import datetime
import re

from .errors import FolioError

_LINE = re.compile(r"([A-Za-z_]+)\s*:\s*(.*)\Z")


def _text(value):
    return value


def _date(value):
    if not re.match(r"\d{4}-\d{2}-\d{2}\Z", value):
        raise ValueError("a date is written 2024-03-31")
    try:
        return datetime.date(int(value[:4]), int(value[5:7]), int(value[8:]))
    except ValueError:
        raise ValueError(f"there is no day {value}") from None


def _list(value):
    return [part.strip() for part in value.split(",") if part.strip()]


def _yes_no(value):
    if value not in ("yes", "no"):
        raise ValueError("write yes or no")
    return value == "yes"


def _template(value):
    if not re.match(r"[A-Za-z0-9_-]+\Z", value):
        raise ValueError("the name of a template is made of letters, digits, - and _")
    return value


# The fields a page can have, and how the value of each is read.
KINDS = {
    "title": _text,
    "date": _date,
    "tags": _list,
    "authors": _list,
    "template": _template,
    "feed": _yes_no,
}


class Field:
    """One field: its name, its value already read, and where it was written."""

    def __init__(self, name, value, file, line):
        self.name = name
        self.value = value
        self.file = file
        self.line = line

    @property
    def is_list(self):
        return isinstance(self.value, list)

    def extend(self, other):
        """Puts the items of another field after those of this one."""
        for item in other.value:
            if item not in self.value:
                self.value.append(item)


def read_field(name, text, file, line):
    """A field from its name and the text written for it."""
    if name not in KINDS:
        raise FolioError(f"there is no field {name!r}; the fields are: {', '.join(KINDS)}", file, line)
    if text == "":
        raise FolioError(f"the field {name!r} has no value", file, line)
    try:
        return Field(name, KINDS[name](text), file, line)
    except ValueError as e:
        raise FolioError(f"{name}: {e}", file, line) from None


def split_page(text, file):
    """The fields of a page, its body, and the number of the line where the body starts.

    The fields are a dict by name. A page whose first line is not `---` has none.
    """
    lines = text.split("\n")
    if lines[0].rstrip() != "---":
        return {}, text, 1
    fields = {}
    for number, line in enumerate(lines[1:], start=2):
        line = line.strip()
        if line == "---":
            return fields, "\n".join(lines[number:]), number + 1
        if line == "" or line.startswith("#"):
            continue
        m = _LINE.match(line)
        if not m:
            raise FolioError("a field is written  name: value", file, number)
        name = m.group(1)
        if name in fields:
            raise FolioError(f"the field {name!r} is given twice", file, number)
        fields[name] = read_field(name, m.group(2).strip(), file, number)
    raise FolioError("the fields at the top are not closed by a line  ---", file, 1)
