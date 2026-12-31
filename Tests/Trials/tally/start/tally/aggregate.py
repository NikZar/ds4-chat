"""One value from many: the sums and counts of `tally group` and `tally total`.

A summary is written  NAME(COLUMN)  or  NAME(COLUMN) as TITLE, and  count()  counts rows.
"""

import re

from .errors import TallyError
from .values import is_number, order_key, show

_SPEC = re.compile(r"\s*([a-z_]+)\s*\(\s*([^()]*?)\s*\)\s*(?:\s+as\s+([A-Za-z_][A-Za-z_0-9]*))?\s*\Z")


def _numbers(cells, name):
    found = []
    for cell in cells:
        if cell is None:
            found.append(0)
        elif is_number(cell):
            found.append(cell)
        else:
            raise TallyError(f"{name}() needs numbers, and found {show(cell)!r}")
    return found


def _sum(cells):
    return sum(_numbers(cells, "sum"))


def _mean(cells):
    numbers = _numbers(cells, "mean")
    return sum(numbers) / len(numbers) if numbers else None


def _median(cells):
    numbers = sorted(_numbers(cells, "median"))
    if not numbers:
        return None
    half = len(numbers) // 2
    if len(numbers) % 2:
        return numbers[half]
    return (numbers[half - 1] + numbers[half]) / 2


def _min(cells):
    present = [c for c in cells if c is not None]
    return min(present, key=order_key) if present else None


def _max(cells):
    present = [c for c in cells if c is not None]
    return max(present, key=order_key) if present else None


def _count(cells):
    return sum(1 for c in cells if c is not None)


def _distinct(cells):
    return len({c for c in cells if c is not None})


def _first(cells):
    return next((c for c in cells if c is not None), None)


def _last(cells):
    return next((c for c in reversed(cells) if c is not None), None)


SUMMARIES = {
    "sum": _sum,
    "mean": _mean,
    "median": _median,
    "min": _min,
    "max": _max,
    "count": _count,
    "distinct": _distinct,
    "first": _first,
    "last": _last,
}


class Summary:
    """One summary asked for on the command line, such as  sum(price) as total."""

    def __init__(self, text):
        m = _SPEC.match(text)
        if not m:
            raise TallyError(f"cannot read the summary {text!r}; write it as  sum(price)  or  sum(price) as total")
        self.name, self.column, title = m.group(1), m.group(2), m.group(3)
        if self.name not in SUMMARIES:
            raise TallyError(f"no summary named {self.name!r}; there are: {', '.join(sorted(SUMMARIES))}")
        if self.column == "" and self.name != "count":
            raise TallyError(f"{self.name}() needs a column")
        self.title = title or (f"{self.name}_{self.column}" if self.column else "count")

    def of(self, table):
        """The value of this summary for a table."""
        if self.column == "":
            return len(table)
        return SUMMARIES[self.name](table.column(self.column))
