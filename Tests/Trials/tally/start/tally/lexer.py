"""Expressions, first step: text into tokens.

    price * 2 >= 10 and not (status = "held")

A token is (kind, value, position). The kinds: number, string, name, op, end.
"""

from .errors import ExpressionError

KEYWORDS = ("and", "or", "not", "true", "false", "empty")

# Longest first, so that '>=' is not read as '>' and '='.
OPERATORS = ("<=", ">=", "!=", "<>", "=", "<", ">", "+", "-", "*", "/", "%", "(", ")", ",")

_NAME_START = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_"
_NAME_REST = _NAME_START + "0123456789"
_DIGITS = "0123456789"


class Token:
    __slots__ = ("kind", "value", "position")

    def __init__(self, kind, value, position):
        self.kind = kind
        self.value = value
        self.position = position

    def __repr__(self):
        return f"Token({self.kind!r}, {self.value!r}, {self.position})"

    def is_op(self, *symbols):
        return self.kind == "op" and self.value in symbols

    def is_word(self, *words):
        return self.kind == "name" and self.value.lower() in words


def tokens(text):
    """All the tokens of an expression, ending with one of kind 'end'."""
    found = []
    i = 0
    n = len(text)
    while i < n:
        c = text[i]
        if c in " \t\r\n":
            i += 1
            continue
        if c in _DIGITS or (c == "." and i + 1 < n and text[i + 1] in _DIGITS):
            i = _number(text, i, found)
            continue
        if c in "\"'":
            i = _string(text, i, found)
            continue
        if c in _NAME_START:
            j = i + 1
            while j < n and text[j] in _NAME_REST:
                j += 1
            found.append(Token("name", text[i:j], i))
            i = j
            continue
        if c == "[":
            # A column whose name has spaces or signs: [unit price]
            j = text.find("]", i)
            if j < 0:
                raise ExpressionError("a [ without its ]", i)
            name = text[i + 1:j].strip()
            if not name:
                raise ExpressionError("an empty column name", i)
            found.append(Token("column", name, i))
            i = j + 1
            continue
        for symbol in OPERATORS:
            if text.startswith(symbol, i):
                found.append(Token("op", "!=" if symbol == "<>" else symbol, i))
                i += len(symbol)
                break
        else:
            raise ExpressionError(f"unexpected character {c!r}", i)
    found.append(Token("end", None, n))
    return found


def _number(text, i, found):
    n = len(text)
    j = i
    while j < n and text[j] in _DIGITS:
        j += 1
    is_float = False
    if j < n and text[j] == "." and j + 1 < n and text[j + 1] in _DIGITS:
        is_float = True
        j += 1
        while j < n and text[j] in _DIGITS:
            j += 1
    elif j < n and text[j] == "." and i == j:
        is_float = True
        j += 1
        while j < n and text[j] in _DIGITS:
            j += 1
    if j < n and text[j] in _NAME_START:
        raise ExpressionError("a number followed by letters", j)
    piece = text[i:j]
    found.append(Token("number", float(piece) if is_float else int(piece), i))
    return j


def _string(text, i, found):
    quote = text[i]
    j = i + 1
    n = len(text)
    out = []
    while j < n:
        c = text[j]
        if c == "\\" and j + 1 < n:
            out.append({"n": "\n", "t": "\t"}.get(text[j + 1], text[j + 1]))
            j += 2
            continue
        if c == quote:
            found.append(Token("string", "".join(out), i))
            return j + 1
        out.append(c)
        j += 1
    raise ExpressionError("a string without its closing quote", i)
