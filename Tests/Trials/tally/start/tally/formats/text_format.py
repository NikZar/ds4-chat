from ..values import show


def write(table):
    """Columns lined up with spaces: numbers to the right, the rest to the left."""
    cells = [[show(cell) for cell in row] for row in table.rows]
    widths = [len(name) for name in table.columns]
    for row in cells:
        for i, cell in enumerate(row):
            widths[i] = max(widths[i], len(cell))
    right = [kind in ("int", "float") for kind in table.kinds]

    def line(parts):
        padded = [p.rjust(widths[i]) if right[i] else p.ljust(widths[i]) for i, p in enumerate(parts)]
        return "  ".join(padded).rstrip()

    lines = [line(table.columns), line(["-" * w for w in widths])]
    lines += [line(row) for row in cells]
    return "\n".join(lines) + "\n"
