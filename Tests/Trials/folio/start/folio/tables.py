"""Tables in the text of a page.

    | Flour | Water |
    | :--- | ---: |
    | 500 g | 400 ml |

The second line says how each column is set: `---` or `:---` to the left, `---:` to the right,
`:---:` in the middle. The first line is the head of the table.
"""

import re

from .inline import render_inline

_RULE = re.compile(r":?-{3,}:?\Z")


def is_row(line):
    """Whether a line of text is written as a row of a table."""
    return len(line) > 1 and line.startswith("|") and line.endswith("|")


def starts_table(line, following):
    """Whether these two lines are the head of a table and the line of dashes under it."""
    return is_row(line) and is_row(following) and all(_RULE.match(cell) for cell in _cells(following))


def _cells(line):
    """The cells of a row. A backslash keeps a bar inside its cell."""
    parts = re.split(r"(?<!\\)\|", line[1:-1])
    return [part.replace("\\|", "|").strip() for part in parts]


def _side(rule):
    """How a column is set, from its piece of the second line; None to the left."""
    if rule.startswith(":") and rule.endswith(":"):
        return "center"
    return "right" if rule.endswith(":") else None


class Table:
    """The sides of the columns, and the rows as pairs of line and cells, the head first.

    Every row has as many cells as the head: the missing ones are empty, and the others are
    left out.
    """

    def __init__(self, lines, first_line):
        self.sides = [_side(cell) for cell in _cells(lines[1])]
        head = _cells(lines[0])
        self.sides = (self.sides + [None] * len(head))[:len(head)]
        self.rows = [(first_line, head)]
        for number, line in enumerate(lines[2:], start=first_line + 2):
            cells = _cells(line)
            self.rows.append((number, (cells + [""] * len(head))[:len(head)]))

    def render(self, linker):
        out = ["<table>"]
        for i, (line, cells) in enumerate(self.rows):
            out.append(self._row("th" if i == 0 else "td", line, cells, linker))
        out.append("</table>")
        return "\n".join(out) + "\n"

    def _row(self, mark, line, cells, linker):
        written = []
        for side, cell in zip(self.sides, cells):
            style = f' style="text-align: {side}"' if side else ""
            written.append(f"<{mark}{style}>{render_inline(cell, line, linker)}</{mark}>")
        return "<tr>" + "".join(written) + "</tr>"
