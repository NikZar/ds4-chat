"""Reading a template into a tree of nodes.

    {{ page.title }}                       a value, escaped
    {{ page.tags | count }}                a value through a filter
    {% for p in pages %} ... {% endfor %}
    {% if page.date %} ... {% else %} ... {% endif %}      also  {% if not page.date %}
    {% include "head" %}                   another template in this place

The nodes are tuples whose first item says what they are and whose second is their line:

    ("text", line, text)                   ("value", line, path, filters)
    ("for", line, name, path, inside)      ("if", line, path, negated, yes, no)
    ("include", line, name)

A path is a list of names. A filter is a pair: its name, and its argument or None.
"""

import re

from .errors import FolioError

_PIECE = re.compile(r"\{\{(.*?)\}\}|\{%(.*?)%\}", re.S)
_PATH = re.compile(r"[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*\Z")
_FILTER = re.compile(r"""([a-z_]+)(?:\s+"([^"]*)")?\Z""")
_BAR = re.compile(r"""\|(?=(?:[^"]*"[^"]*")*[^"]*\Z)""")
_FOR = re.compile(r"for\s+([A-Za-z_][A-Za-z0-9_]*)\s+in\s+(\S+)\Z")
_IF = re.compile(r"if\s+(not\s+)?(\S+)\Z")
_INCLUDE = re.compile(r'include\s+"([A-Za-z0-9_-]+)"\Z')


def parse_template(text, file):
    """The nodes of a template. `file` is its name in a mistake."""
    return _Parser(_pieces(text), file).all()


def _pieces(text):
    """The template cut into (kind, text, line), where kind is text, value or tag."""
    found = []
    at = 0
    line = 1
    for m in _PIECE.finditer(text):
        before = text[at:m.start()]
        if before:
            found.append(("text", before, line))
        line += before.count("\n")
        kind = "value" if m.group(1) is not None else "tag"
        found.append((kind, (m.group(1) if kind == "value" else m.group(2)).strip(), line))
        line += m.group(0).count("\n")
        at = m.end()
        # A tag alone at the end of a line does not leave an empty line behind it.
        if kind == "tag" and text[at:at + 1] == "\n":
            at += 1
            line += 1
    if text[at:]:
        found.append(("text", text[at:], line))
    return found


class _Parser:
    def __init__(self, pieces, file):
        self.pieces = pieces
        self.file = file
        self.at = 0

    def fail(self, message, line):
        raise FolioError(message, self.file, line)

    def path(self, text, line):
        if not _PATH.match(text):
            self.fail(f"cannot read the name {text!r}", line)
        return text.split(".")

    def all(self):
        nodes, closing = self.until()
        if closing is not None:
            self.fail(f"{{% {closing[0]} %}} closes nothing", closing[1])
        return nodes

    def until(self, *ends):
        """The nodes up to one of these tags, and that tag with its line; None at the end of the text."""
        nodes = []
        while self.at < len(self.pieces):
            kind, text, line = self.pieces[self.at]
            self.at += 1
            if kind == "text":
                nodes.append(("text", line, text))
            elif kind == "value":
                nodes.append(self.value(text, line))
            elif text in ends or text in ("else", "endif", "endfor"):
                if ends and text not in ends:
                    self.fail(f"{{% {text} %}} where {{% {ends[-1]} %}} was expected", line)
                return nodes, (text, line)
            else:
                nodes.append(self.tag(text, line))
        return nodes, None

    def value(self, text, line):
        path, *rest = [part.strip() for part in _BAR.split(text)]
        filters = []
        for part in rest:
            m = _FILTER.match(part)
            if not m:
                self.fail(f"cannot read the filter {part!r}", line)
            filters.append((m.group(1), m.group(2)))
        return ("value", line, self.path(path, line), filters)

    def tag(self, text, line):
        word = text.split(None, 1)[0] if text else ""
        if word == "for":
            return self.loop(text, line)
        if word == "if":
            return self.choice(text, line)
        if word == "include":
            m = _INCLUDE.match(text)
            if not m:
                self.fail('an include is written  {% include "name" %}', line)
            return ("include", line, m.group(1))
        self.fail(f"there is no tag {word!r}", line)

    def loop(self, text, line):
        m = _FOR.match(text)
        if not m:
            self.fail("a loop is written  {% for name in list %}", line)
        inside, closing = self.until("endfor")
        if closing is None:
            self.fail("this {% for %} is not closed", line)
        return ("for", line, m.group(1), self.path(m.group(2), line), inside)

    def choice(self, text, line):
        m = _IF.match(text)
        if not m:
            self.fail("a choice is written  {% if name %}  or  {% if not name %}", line)
        yes, closing = self.until("else", "endif")
        no = []
        if closing is not None and closing[0] == "else":
            no, closing = self.until("endif")
        if closing is None:
            self.fail("this {% if %} is not closed", line)
        return ("if", line, self.path(m.group(2), line), m.group(1) is not None, yes, no)
