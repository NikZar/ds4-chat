"""A table: named columns, each of one kind, and rows of values."""

import csv
import io

from . import values
from .errors import ColumnError, DataError


class Table:
    def __init__(self, columns, kinds, rows):
        if len(columns) != len(kinds):
            raise ValueError("one kind for each column")
        self.columns = list(columns)
        self.kinds = list(kinds)
        self.rows = [list(r) for r in rows]

    # Reading

    @classmethod
    def from_text(cls, text, delimiter=","):
        """A table from the text of a CSV file. The first line names the columns."""
        reader = csv.reader(io.StringIO(text), delimiter=delimiter)
        try:
            lines = [line for line in reader if line]
        except csv.Error as e:
            raise DataError(f"not a table: {e}") from None
        if not lines:
            raise DataError("the file is empty")
        header = [name.strip() for name in lines[0]]
        if len(set(header)) != len(header):
            raise DataError("two columns have the same name")
        if any(name == "" for name in header):
            raise DataError("a column has no name")
        body = []
        for number, line in enumerate(lines[1:], start=2):
            if len(line) > len(header):
                raise DataError(f"line {number} has {len(line)} cells, and there are {len(header)} columns")
            body.append(line + [""] * (len(header) - len(line)))
        kinds = [values.kind_of_column(row[i] for row in body) for i in range(len(header))]
        rows = [[values.convert(cell, kinds[i]) for i, cell in enumerate(row)] for row in body]
        return cls(header, kinds, rows)

    @classmethod
    def from_file(cls, path, delimiter=","):
        try:
            with open(path, newline="", encoding="utf-8") as f:
                text = f.read()
        except OSError as e:
            raise DataError(f"cannot read {path}: {e.strerror}") from None
        except UnicodeDecodeError:
            raise DataError(f"{path} is not text") from None
        return cls.from_text(text, delimiter)

    # Looking

    def __len__(self):
        return len(self.rows)

    def index(self, name):
        try:
            return self.columns.index(name)
        except ValueError:
            raise ColumnError(name, self.columns) from None

    def column(self, name):
        i = self.index(name)
        return [row[i] for row in self.rows]

    def kind(self, name):
        return self.kinds[self.index(name)]

    def records(self):
        """Each row as a dict from column name to value."""
        return [dict(zip(self.columns, row)) for row in self.rows]

    # Making new tables. None of these changes the table it is called on.

    def select(self, names):
        """Only these columns, in this order."""
        picked = [self.index(n) for n in names]
        return Table([self.columns[i] for i in picked], [self.kinds[i] for i in picked],
                     [[row[i] for i in picked] for row in self.rows])

    def where(self, keep):
        """Only the rows for which keep(record) is true."""
        rows = [row for row in self.rows if keep(dict(zip(self.columns, row)))]
        return Table(self.columns, self.kinds, rows)

    def sort(self, names, descending=False):
        """Rows ordered by these columns, the first one counting most. Rows that are equal keep their order."""
        picked = [self.index(n) for n in names]

        def key(row):
            return [values.order_key(row[i]) for i in picked]

        return Table(self.columns, self.kinds, sorted(self.rows, key=key, reverse=descending))

    def head(self, count):
        return Table(self.columns, self.kinds, self.rows[:count])

    def with_column(self, name, kind, cells):
        """This table with one more column at the end, or with the column of that name replaced."""
        cells = list(cells)
        if len(cells) != len(self.rows):
            raise ValueError("one cell for each row")
        if name in self.columns:
            i = self.columns.index(name)
            kinds = list(self.kinds)
            kinds[i] = kind
            rows = [row[:i] + [cell] + row[i + 1:] for row, cell in zip(self.rows, cells)]
            return Table(self.columns, kinds, rows)
        return Table(self.columns + [name], self.kinds + [kind], [row + [cell] for row, cell in zip(self.rows, cells)])

    def groups(self, names):
        """The rows gathered by the values of these columns: a list of (key values, Table), in order of first sight."""
        picked = [self.index(n) for n in names]
        found = {}
        for row in self.rows:
            key = tuple(row[i] for i in picked)
            found.setdefault(key, []).append(row)
        return [(list(key), Table(self.columns, self.kinds, rows)) for key, rows in found.items()]


def kind_of_values(cells):
    """The kind of a column made by a computation, from its values."""
    import datetime

    kind = "empty"
    for cell in cells:
        if cell is None:
            one = "empty"
        elif isinstance(cell, bool):
            one = "bool"
        elif isinstance(cell, int):
            one = "int"
        elif isinstance(cell, float):
            one = "float"
        elif isinstance(cell, datetime.date):
            one = "date"
        else:
            one = "text"
        kind = values.widen(kind, one)
    return "text" if kind == "empty" else kind
