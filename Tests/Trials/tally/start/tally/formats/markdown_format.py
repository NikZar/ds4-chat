from ..values import show


def _cell(text):
    return text.replace("|", "\\|").replace("\n", " ")


def write(table):
    """A Markdown table. Number columns are marked to line up on the right."""
    marks = ["---:" if kind in ("int", "float") else "---" for kind in table.kinds]
    lines = ["| " + " | ".join(_cell(name) for name in table.columns) + " |", "| " + " | ".join(marks) + " |"]
    for row in table.rows:
        lines.append("| " + " | ".join(_cell(show(cell)) for cell in row) + " |")
    return "\n".join(lines) + "\n"
