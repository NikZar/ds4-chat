"""What a cell can hold, and how text read from a file becomes a value.

A cell is None (empty), a bool, an int, a float, a date or a str. A column has one kind:
the narrowest that fits every cell of it.
"""

import datetime
import re

KINDS = ("empty", "bool", "int", "float", "date", "text")

_INT = re.compile(r"[+-]?\d+\Z")
_FLOAT = re.compile(r"[+-]?(\d+\.\d*|\.\d+|\d+)([eE][+-]?\d+)?\Z")
_DATE = re.compile(r"(\d{4})-(\d{2})-(\d{2})\Z")
_TRUE = {"true", "yes"}
_FALSE = {"false", "no"}


def kind_of_text(text):
    """The narrowest kind that can hold this one piece of text."""
    text = text.strip()
    if text == "":
        return "empty"
    if text.lower() in _TRUE or text.lower() in _FALSE:
        return "bool"
    if _INT.match(text):
        return "int"
    if _FLOAT.match(text):
        return "float"
    if _DATE.match(text) and _as_date(text) is not None:
        return "date"
    return "text"


def _as_date(text):
    m = _DATE.match(text)
    if not m:
        return None
    try:
        return datetime.date(int(m.group(1)), int(m.group(2)), int(m.group(3)))
    except ValueError:
        return None


def widen(a, b):
    """The kind that can hold both a cell of kind a and one of kind b."""
    if a == b:
        return a
    if a == "empty":
        return b
    if {a, b} == {"int", "float"}:
        return "float"
    return "text"


def kind_of_column(texts):
    """The kind of a whole column, from the text of its cells."""
    kind = "empty"
    for text in texts:
        kind = widen(kind, kind_of_text(text))
    return "text" if kind == "empty" else kind


def convert(text, kind):
    """One cell as a value of the kind of its column. An empty cell is None in every kind but text."""
    stripped = text.strip()
    if kind == "text":
        return text
    if stripped == "":
        return None
    if kind == "bool":
        return stripped.lower() in _TRUE
    if kind == "int":
        return int(stripped)
    if kind == "float":
        return float(stripped)
    if kind == "date":
        return _as_date(stripped)
    raise ValueError(f"unknown kind {kind!r}")


def show(value):
    """A value as the text a person reads. Floats lose a useless '.0'."""
    if value is None:
        return ""
    if value is True:
        return "true"
    if value is False:
        return "false"
    if isinstance(value, float):
        if value == int(value) and abs(value) < 1e15:
            return str(int(value))
        return repr(round(value, 6))
    if isinstance(value, datetime.date):
        return value.isoformat()
    return str(value)


def is_number(value):
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def order_key(value):
    """A key that puts values of mixed kinds in one order: numbers, then dates, then text."""
    if value is None:
        return (0, 0)
    if isinstance(value, bool):
        return (1, int(value))
    if is_number(value):
        return (1, value)
    if isinstance(value, datetime.date):
        return (2, value.toordinal())
    return (3, str(value))
