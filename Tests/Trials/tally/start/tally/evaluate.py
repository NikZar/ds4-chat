"""Expressions, third step: the value of a tree for one row."""

import datetime

from . import functions
from .errors import ColumnError, ExpressionError
from .parser import parse
from .values import is_number, show


class Expression:
    """An expression read once and asked of many rows."""

    def __init__(self, text):
        self.text = text
        self.tree = parse(text)

    def value(self, record):
        """The value for one row, given as a dict from column name to value."""
        return _value(self.tree, record)

    def holds(self, record):
        """Whether the expression is true for a row. An empty result counts as false."""
        result = self.value(record)
        if result is None:
            return False
        if not isinstance(result, bool):
            raise ExpressionError(f"{self.text!r} gives {show(result)!r}, not true or false")
        return result


def _value(node, record):
    what = node[0]
    if what in ("number", "string", "bool"):
        return node[1]
    if what == "empty":
        return None
    if what == "column":
        if node[1] not in record:
            raise ColumnError(node[1], list(record))
        value = record[node[1]]
        return None if value == "" else value
    if what == "call":
        return functions.call(node[1], [_value(a, record) for a in node[2]])
    if what == "neg":
        x = _value(node[1], record)
        if x is None:
            return None
        if not is_number(x):
            raise ExpressionError(f"cannot negate {show(x)!r}")
        return -x
    if what == "not":
        x = _truth(_value(node[1], record), "not")
        return None if x is None else not x
    if what == "and":
        a = _truth(_value(node[1], record), "and")
        if a is False:
            return False
        b = _truth(_value(node[2], record), "and")
        if b is False:
            return False
        return None if a is None or b is None else True
    if what == "or":
        a = _truth(_value(node[1], record), "or")
        if a is True:
            return True
        b = _truth(_value(node[2], record), "or")
        if b is True:
            return True
        return None if a is None or b is None else False
    if what == "binary":
        return _arithmetic(node[1], _value(node[2], record), _value(node[3], record))
    if what == "compare":
        return _compare(node[1], _value(node[2], record), _value(node[3], record))
    raise ExpressionError(f"cannot work out a {what!r}")


def _truth(value, word):
    if value is None or isinstance(value, bool):
        return value
    raise ExpressionError(f"'{word}' needs true or false, not {show(value)!r}")


def _arithmetic(symbol, a, b):
    if a is None or b is None:
        return None
    if symbol == "+" and isinstance(a, str) and isinstance(b, str):
        return a + b
    if isinstance(a, datetime.date) and is_number(b) and symbol in ("+", "-"):
        days = datetime.timedelta(days=int(b))
        return a + days if symbol == "+" else a - days
    if isinstance(a, datetime.date) and isinstance(b, datetime.date) and symbol == "-":
        return (a - b).days
    if not is_number(a) or not is_number(b):
        raise ExpressionError(f"cannot work out {show(a)!r} {symbol} {show(b)!r}")
    if symbol == "+":
        return a + b
    if symbol == "-":
        return a - b
    if symbol == "*":
        return a * b
    if symbol in ("/", "%") and b == 0:
        raise ExpressionError("division by zero")
    if symbol == "/":
        return a / b
    return a % b


def _compare(symbol, a, b):
    # 'x = empty' and 'x != empty' are the two comparisons that answer for an empty cell.
    if a is None or b is None:
        if symbol == "=":
            return a is None and b is None
        if symbol == "!=":
            return not (a is None and b is None)
        return None
    if is_number(a) != is_number(b) or (not is_number(a) and type(a) is not type(b)):
        if symbol == "=":
            return False
        if symbol == "!=":
            return True
        raise ExpressionError(f"cannot compare {show(a)!r} with {show(b)!r}")
    if symbol == "=":
        return a == b
    if symbol == "!=":
        return a != b
    if symbol == "<":
        return a < b
    if symbol == "<=":
        return a <= b
    if symbol == ">":
        return a > b
    return a >= b
