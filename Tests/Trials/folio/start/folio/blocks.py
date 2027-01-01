"""The text of a page, first half: headings, paragraphs, lists and the other blocks.

`parse` reads the text into a list of blocks, and `render` writes them as HTML. What is inside a
block, such as links and emphasis, is the work of inline.py.
"""

import re

from .errors import FolioError
from .inline import render_inline
from .tables import Table, is_row, starts_table
from .text import escape

_HEADING = re.compile(r"(#{1,4})\s+(.*?)\s*#*\Z")
_BULLET = re.compile(r"[-*]\s+(.*)\Z")
_NUMBER = re.compile(r"\d+\.\s+(.*)\Z")
_RULE = re.compile(r"(-{3,}|\*{3,})\Z")
_FENCE = "```"


class Block:
    """One block. `line` is the line of the file where it starts.

    What `content` holds depends on `kind`: the text of a heading, a paragraph or a piece of
    code; the items of a list, as pairs of line and text; the blocks inside a quote; a Table for
    a table; nothing for a rule. `level` is that of a heading.
    """

    def __init__(self, kind, line, content=None, level=None):
        self.kind = kind
        self.line = line
        self.content = content
        self.level = level

    def __repr__(self):
        return f"<Block {self.kind} at {self.line}>"


# Reading

def parse(text, file, first_line=1):
    """The blocks of a text. `first_line` is the number of its first line in the file."""
    return _Reader(text.split("\n"), file, first_line).blocks()


class _Reader:
    def __init__(self, lines, file, first_line):
        self.lines = [line.rstrip() for line in lines]
        self.file = file
        self.first_line = first_line
        self.at = 0

    @property
    def number(self):
        """The number of the current line in the file."""
        return self.first_line + self.at

    @property
    def line(self):
        return self.lines[self.at]

    def more(self):
        return self.at < len(self.lines)

    def blocks(self):
        found = []
        while self.more():
            if self.line == "":
                self.at += 1
            elif self.line.startswith(_FENCE):
                found.append(self.code())
            elif _HEADING.match(self.line):
                m = _HEADING.match(self.line)
                found.append(Block("heading", self.number, m.group(2), level=len(m.group(1))))
                self.at += 1
            elif _RULE.match(self.line):
                found.append(Block("rule", self.number))
                self.at += 1
            elif self.line.startswith(">"):
                found.append(self.quote())
            elif _BULLET.match(self.line):
                found.append(self.items("bullets", _BULLET))
            elif _NUMBER.match(self.line):
                found.append(self.items("numbers", _NUMBER))
            elif self.at_table():
                found.append(self.table())
            else:
                found.append(self.paragraph())
        return found

    def code(self):
        """What is between two lines ```, as it is."""
        start = self.number
        self.at += 1
        kept = []
        while self.more() and self.line != _FENCE:
            kept.append(self.line)
            self.at += 1
        if not self.more():
            raise FolioError("the code that starts here is not closed by a line  ```", self.file, start)
        self.at += 1
        return Block("code", start, "\n".join(kept))

    def quote(self):
        start = self.number
        inside = []
        while self.more() and self.line.startswith(">"):
            inside.append(re.sub(r"\A> ?", "", self.line))
            self.at += 1
        return Block("quote", start, _Reader(inside, self.file, start).blocks())

    def items(self, kind, pattern):
        """A list. A line that is not an item, and is not empty, goes on with the item before."""
        start = self.number
        found = []
        while self.more() and self.line != "":
            m = pattern.match(self.line)
            if m:
                found.append((self.number, m.group(1)))
            elif self.starts_block():
                break
            else:
                line, text = found[-1]
                found[-1] = (line, text + "\n" + self.line.strip())
            self.at += 1
        return Block(kind, start, found)

    def at_table(self):
        return self.at + 1 < len(self.lines) and starts_table(self.line, self.lines[self.at + 1])

    def table(self):
        start = self.number
        kept = []
        while self.more() and is_row(self.line):
            kept.append(self.line)
            self.at += 1
        return Block("table", start, Table(kept, start))

    def paragraph(self):
        start = self.number
        kept = [self.line.strip()]
        self.at += 1
        while self.more() and self.line != "" and not self.starts_block():
            kept.append(self.line.strip())
            self.at += 1
        return Block("paragraph", start, "\n".join(kept))

    def starts_block(self):
        """Whether the current line starts a block of its own, even without an empty line before."""
        line = self.line
        return (line.startswith((_FENCE, ">")) or _HEADING.match(line) is not None or _RULE.match(line) is not None
                or _BULLET.match(line) is not None or _NUMBER.match(line) is not None or self.at_table())


# Writing

def render(blocks, linker):
    """The HTML of these blocks. `linker` gives the urls of what they point to."""
    return "".join(_WRITERS[block.kind](block, linker) for block in blocks)


def _heading(block, linker):
    inside = render_inline(block.content, block.line, linker)
    return f"<h{block.level}>{inside}</h{block.level}>\n"


def _paragraph(block, linker):
    return f"<p>{render_inline(block.content, block.line, linker)}</p>\n"


def _code(block, linker):
    return f"<pre><code>{escape(block.content)}</code></pre>\n"


def _rule(block, linker):
    return "<hr>\n"


def _quote(block, linker):
    return f"<blockquote>\n{render(block.content, linker)}</blockquote>\n"


def _list(mark):
    def write(block, linker):
        items = "".join(f"<li>{render_inline(text, line, linker)}</li>\n" for line, text in block.content)
        return f"<{mark}>\n{items}</{mark}>\n"
    return write


def _table(block, linker):
    return block.content.render(linker)


_WRITERS = {
    "heading": _heading,
    "paragraph": _paragraph,
    "code": _code,
    "rule": _rule,
    "quote": _quote,
    "bullets": _list("ul"),
    "numbers": _list("ol"),
    "table": _table,
}
