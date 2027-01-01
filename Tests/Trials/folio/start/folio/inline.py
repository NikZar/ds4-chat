"""The text of a page, second half: what is inside a paragraph, a heading or an item.

    `code`   **strong**   *emphasis*   [text](address)   ![text](address)   [[page]]   [[page|text]]
"""

import re

from .text import escape

# The order matters: what is inside code is left as it is, and ** is looked for before *.
_MARKS = re.compile(r"""
    `(?P<code>[^`]+)`
  | \[\[ (?P<page>[^\[\]|]+) (?: \| (?P<page_text>[^\[\]]+) )? \]\]
  | !\[ (?P<image_text>[^\[\]]*) \]\( (?P<image>[^()\s]+) \)
  | \[ (?P<link_text>[^\[\]]+) \]\( (?P<link>[^()\s]+) \)
  | \*\* (?P<strong>\S(?:.*?\S)??) \*\*
  | \* (?P<emphasis>\S(?:.*?\S)??) \*
  | \\ (?P<plain>[\\`*\[\]!])
""", re.X | re.S)


def render_inline(text, line, linker):
    """The HTML of a piece of text that starts at this line of its file."""
    out = []
    at = 0
    for m in _MARKS.finditer(text):
        out.append(escape(text[at:m.start()]))
        here = line + text.count("\n", 0, m.start())
        out.append(_write(m, here, linker))
        at = m.end()
    out.append(escape(text[at:]))
    return "".join(out)


def _write(m, line, linker):
    """The HTML of one mark."""
    kind = m.lastgroup
    if kind == "code":
        return f"<code>{escape(m.group('code'))}</code>"
    if kind in ("page", "page_text"):
        url, title = linker.to_page(m.group("page").strip(), line)
        text = m.group("page_text")
        inside = escape(title) if text is None else render_inline(text.strip(), line, linker)
        return f'<a href="{escape(url)}">{inside}</a>'
    if kind == "image":
        return f'<img src="{escape(linker.to_address(m.group("image")))}" alt="{escape(m.group("image_text"))}">'
    if kind == "link":
        inside = render_inline(m.group("link_text"), line, linker)
        return f'<a href="{escape(linker.to_address(m.group("link")))}">{inside}</a>'
    if kind == "strong":
        return f"<strong>{render_inline(m.group('strong'), line, linker)}</strong>"
    if kind == "emphasis":
        return f"<em>{render_inline(m.group('emphasis'), line, linker)}</em>"
    return escape(m.group("plain"))
