"""Expressions, second step: tokens into a tree.

The tree is made of tuples, the first item saying what the node is:

    ("number", 3)  ("string", "a")  ("bool", True)  ("empty",)
    ("column", "price")
    ("call", "round", [args])
    ("neg", x)  ("not", x)
    ("binary", "+", a, b)      for + - * / %
    ("compare", "<", a, b)     for = != < <= > >=
    ("and", a, b)  ("or", a, b)

From the loosest to the tightest:  or, and, not, comparison, + -, * / %, unary -, atoms.
"""

from .errors import ExpressionError
from .lexer import tokens

COMPARISONS = ("=", "!=", "<", "<=", ">", ">=")


class _Reader:
    def __init__(self, text):
        self.text = text
        self.tokens = tokens(text)
        self.at = 0

    @property
    def token(self):
        return self.tokens[self.at]

    def advance(self):
        token = self.tokens[self.at]
        if token.kind != "end":
            self.at += 1
        return token

    def fail(self, message):
        raise ExpressionError(message, self.token.position)

    def expect_op(self, symbol):
        if not self.token.is_op(symbol):
            self.fail(f"expected {symbol!r}")
        return self.advance()

    # One method for each level, loosest first.

    def expression(self):
        return self.either()

    def either(self):
        left = self.both()
        while self.token.is_word("or"):
            self.advance()
            left = ("or", left, self.both())
        return left

    def both(self):
        left = self.negation()
        while self.token.is_word("and"):
            self.advance()
            left = ("and", left, self.negation())
        return left

    def negation(self):
        if self.token.is_word("not"):
            self.advance()
            return ("not", self.negation())
        return self.comparison()

    def comparison(self):
        left = self.sum()
        if self.token.is_op(*COMPARISONS):
            symbol = self.advance().value
            right = self.sum()
            if self.token.is_op(*COMPARISONS):
                self.fail("comparisons cannot be chained; join two with 'and'")
            return ("compare", symbol, left, right)
        return left

    def sum(self):
        left = self.product()
        while self.token.is_op("+", "-"):
            symbol = self.advance().value
            left = ("binary", symbol, left, self.product())
        return left

    def product(self):
        left = self.unary()
        while self.token.is_op("*", "/", "%"):
            symbol = self.advance().value
            left = ("binary", symbol, left, self.unary())
        return left

    def unary(self):
        if self.token.is_op("-"):
            self.advance()
            return ("neg", self.unary())
        if self.token.is_op("+"):
            self.advance()
            return self.unary()
        return self.atom()

    def atom(self):
        token = self.token
        if token.kind == "number":
            self.advance()
            return ("number", token.value)
        if token.kind == "string":
            self.advance()
            return ("string", token.value)
        if token.kind == "column":
            self.advance()
            return ("column", token.value)
        if token.is_op("("):
            self.advance()
            inner = self.expression()
            self.expect_op(")")
            return inner
        if token.kind == "name":
            word = token.value.lower()
            if word in ("true", "false"):
                self.advance()
                return ("bool", word == "true")
            if word == "empty":
                self.advance()
                return ("empty",)
            if word in ("and", "or", "not"):
                self.fail(f"{token.value!r} cannot start a value")
            self.advance()
            if self.token.is_op("("):
                return ("call", word, self.arguments())
            return ("column", token.value)
        if token.kind == "end":
            self.fail("the expression ends too early")
        self.fail(f"unexpected {token.value!r}")

    def arguments(self):
        self.expect_op("(")
        found = []
        if self.token.is_op(")"):
            self.advance()
            return found
        while True:
            found.append(self.expression())
            if self.token.is_op(","):
                self.advance()
                continue
            self.expect_op(")")
            return found


def parse(text):
    """The tree of an expression. Raises ExpressionError when it cannot be read."""
    if not text.strip():
        raise ExpressionError("an empty expression")
    reader = _Reader(text)
    tree = reader.expression()
    if reader.token.kind != "end":
        reader.fail(f"unexpected {reader.token.value!r}")
    return tree


def columns_used(tree):
    """The names of the columns an expression reads, each once, in order of first use."""
    found = []

    def walk(node):
        if node[0] == "column":
            if node[1] not in found:
                found.append(node[1])
        elif node[0] == "call":
            for a in node[2]:
                walk(a)
        else:
            for part in node[1:]:
                if isinstance(part, tuple):
                    walk(part)

    walk(tree)
    return found
