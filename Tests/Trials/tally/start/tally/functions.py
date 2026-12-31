"""The functions an expression can call: round(price, 1), upper(name), year(day)...

Each function takes values and gives a value. An empty argument gives an empty result,
unless the function is one of those made to deal with empty cells.
"""

import datetime
import math

from .errors import ExpressionError
from .values import is_number, show

# name -> (function, least arguments, most arguments or None for any number, passes empty on)
REGISTRY = {}


def function(name, least, most, passes_empty=True):
    def register(f):
        REGISTRY[name] = (f, least, most, passes_empty)
        return f
    return register


def call(name, arguments):
    """The result of one call. Raises ExpressionError for an unknown name or a wrong number of arguments."""
    entry = REGISTRY.get(name)
    if entry is None:
        raise ExpressionError(f"no function named {name!r}")
    f, least, most, passes_empty = entry
    if len(arguments) < least or (most is not None and len(arguments) > most):
        if most is None:
            wanted = f"at least {least}"
        elif least == most:
            wanted = str(least)
        else:
            wanted = f"{least} to {most}"
        raise ExpressionError(f"{name}() takes {wanted} argument{'s' if wanted != '1' else ''}, not {len(arguments)}")
    if passes_empty and any(a is None for a in arguments):
        return None
    return f(*arguments)


def _number(value, name):
    if not is_number(value):
        raise ExpressionError(f"{name}() needs a number, not {show(value)!r}")
    return value


def _text(value):
    return value if isinstance(value, str) else show(value)


def _date(value, name):
    if not isinstance(value, datetime.date):
        raise ExpressionError(f"{name}() needs a date, not {show(value)!r}")
    return value


# Numbers

@function("abs", 1, 1)
def _abs(x):
    return abs(_number(x, "abs"))


@function("round", 1, 2)
def _round(x, places=0):
    x = _number(x, "round")
    places = _number(places, "round")
    if places != int(places):
        raise ExpressionError("round() needs a whole number of places")
    # Halves go away from zero, as on paper; Python's own round() sends them to the even neighbour.
    factor = 10 ** int(places)
    scaled = abs(x) * factor
    whole = math.floor(scaled + 0.5 + 1e-9)
    result = math.copysign(whole / factor, x)
    return int(result) if places <= 0 else result


@function("floor", 1, 1)
def _floor(x):
    return math.floor(_number(x, "floor"))


@function("ceil", 1, 1)
def _ceil(x):
    return math.ceil(_number(x, "ceil"))


@function("sqrt", 1, 1)
def _sqrt(x):
    x = _number(x, "sqrt")
    if x < 0:
        raise ExpressionError("sqrt() of a negative number")
    return math.sqrt(x)


@function("least", 1, None)
def _least(*xs):
    return min(_number(x, "least") for x in xs)


@function("greatest", 1, None)
def _greatest(*xs):
    return max(_number(x, "greatest") for x in xs)


@function("number", 1, 1)
def _to_number(x):
    if is_number(x):
        return x
    text = _text(x).strip().replace(",", "")
    try:
        return int(text)
    except ValueError:
        pass
    try:
        return float(text)
    except ValueError:
        raise ExpressionError(f"number() cannot read {text!r}") from None


# Text

@function("upper", 1, 1)
def _upper(s):
    return _text(s).upper()


@function("lower", 1, 1)
def _lower(s):
    return _text(s).lower()


@function("trim", 1, 1)
def _trim(s):
    return _text(s).strip()


@function("length", 1, 1)
def _length(s):
    return len(_text(s))


@function("text", 1, 1)
def _to_text(x):
    return show(x)


@function("contains", 2, 2)
def _contains(s, piece):
    return _text(piece) in _text(s)


@function("starts", 2, 2)
def _starts(s, piece):
    return _text(s).startswith(_text(piece))


@function("ends", 2, 2)
def _ends(s, piece):
    return _text(s).endswith(_text(piece))


@function("replace", 3, 3)
def _replace(s, old, new):
    old = _text(old)
    if old == "":
        raise ExpressionError("replace() needs something to look for")
    return _text(s).replace(old, _text(new))


@function("substr", 2, 3)
def _substr(s, start, count=None):
    """Characters from position `start`, the first being 1, as in a spreadsheet."""
    s = _text(s)
    start = _number(start, "substr")
    if start < 1:
        raise ExpressionError("substr() counts positions from 1")
    begin = int(start) - 1
    if count is None:
        return s[begin:]
    count = _number(count, "substr")
    if count < 0:
        raise ExpressionError("substr() cannot take a negative count")
    return s[begin:begin + int(count)]


@function("concat", 1, None, passes_empty=False)
def _concat(*parts):
    return "".join(show(p) for p in parts)


# Dates

@function("year", 1, 1)
def _year(d):
    return _date(d, "year").year


@function("month", 1, 1)
def _month(d):
    return _date(d, "month").month


@function("day", 1, 1)
def _day(d):
    return _date(d, "day").day


@function("weekday", 1, 1)
def _weekday(d):
    """Monday is 1, Sunday is 7."""
    return _date(d, "weekday").isoweekday()


@function("date", 3, 3)
def _make_date(y, m, d):
    try:
        return datetime.date(int(_number(y, "date")), int(_number(m, "date")), int(_number(d, "date")))
    except ValueError:
        raise ExpressionError(f"date() cannot make {show(y)}-{show(m)}-{show(d)}") from None


@function("days_between", 2, 2)
def _days_between(a, b):
    """How many days from a to b: negative when b comes first."""
    return (_date(b, "days_between") - _date(a, "days_between")).days


@function("add_days", 2, 2)
def _add_days(d, n):
    return _date(d, "add_days") + datetime.timedelta(days=int(_number(n, "add_days")))


# Empty cells and choices

@function("is_empty", 1, 1, passes_empty=False)
def _is_empty(x):
    return x is None or x == ""


@function("if", 3, 3, passes_empty=False)
def _if(test, yes, no):
    return yes if test else no


def names():
    return sorted(REGISTRY)
