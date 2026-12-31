"""The grader of the exercise.

    python3 grade.py REPO STAGE

Prints a JSON object: the name of each check, and "pass" or what went wrong. A stage is graded
with the checks of the stages before it too. The checks named "kept: ..." are true from the
start and must stay true; the others are false until their stage is done.

It only reads REPO: each check runs the tool on files it writes in a temporary folder.
"""

import csv
import io
import json
import os
import subprocess
import sys
import tempfile

REPO = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else "."
WORK = tempfile.mkdtemp(prefix="tally-grade-")
CHECKS = []


def check(stage, name):
    def register(f):
        CHECKS.append((stage, name, f))
        return f
    return register


def data(text):
    handle, path = tempfile.mkstemp(suffix=".csv", dir=WORK)
    with os.fdopen(handle, "w", encoding="utf-8", newline="") as f:
        f.write(text)
    return path


def tally(*arguments):
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1", PYTHONPATH=REPO)
    p = subprocess.run([sys.executable, "-m", "tally", *arguments], cwd=WORK, env=env, capture_output=True, text=True, timeout=30)
    return p.returncode, p.stdout, p.stderr


def rows(*arguments):
    """The result of a command as a list of lists, header first. The command must end well."""
    code, out, err = tally(*arguments, "--format", "csv")
    assert code == 0, f"exit {code}: {err.strip()[-300:]}"
    return list(csv.reader(io.StringIO(out)))


def column(name, *arguments):
    table = rows(*arguments)
    assert name in table[0], f"no column {name!r} in {table[0]}"
    i = table[0].index(name)
    return [r[i] for r in table[1:]]


def same(found, wanted):
    assert found == wanted, f"got {found!r}, wanted {wanted!r}"


def number(text):
    assert text != "", "got an empty cell, wanted a number"
    return float(text)


def mistake(*arguments):
    """The command must refuse in the usual way: exit code 2 and one line starting with 'tally:'."""
    code, out, err = tally(*arguments)
    assert code == 2, f"exit {code}, wanted 2: {(err or out).strip()[-200:]}"
    assert err.startswith("tally:") and "Traceback" not in err, f"not the usual one line: {err.strip()[-200:]}"


ORDERS = ("id,day,customer,status,item,quantity,price,note\n"
          "1,2024-03-01,Ada,open,kettle,2,24.50,\n"
          "2,2024-03-01,Brook,shipped,mug,6,8,gift\n"
          "3,2024-03-02,Ada,held,teapot,1,120,\n"
          "4,2024-03-04,Chidi,open,mug,12,8,\n"
          "5,,Dana,shipped,kettle,1,24.50,fragile\n"
          "6,2024-03-05,Brook,open,tray,3,,price to be agreed\n"
          "7,2024-03-07,Chidi,cancelled,teapot,,120,\n"
          "8,2024-03-08,Ada,shipped,spoon,24,1.75,\n")


# Kept from the start

@check(0, "kept: the tests of the project pass")
def _():
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
    p = subprocess.run([sys.executable, "-m", "unittest", "discover", "-s", "tests"], cwd=REPO, env=env, capture_output=True, text=True, timeout=120)
    assert p.returncode == 0, p.stderr.strip()[-300:]


@check(0, "kept: where, columns and arithmetic")
def _():
    f = data("city,units,price\nOslo,3,2.5\nBergen,10,4\nOslo,5,2.5\n")
    same(rows("where", f, "units * price > 10 and not (city = 'x')", "--columns", "city,units"), [["city", "units"], ["Bergen", "10"], ["Oslo", "5"]])
    same(rows("columns", f)[1:], [["city", "text"], ["units", "int"], ["price", "float"]])


@check(0, "kept: group and the text format")
def _():
    f = data("city,units,price\nOslo,3,2.5\nBergen,10,4\nOslo,5,2.5\n")
    same(rows("group", f, "--by", "city", "--agg", "sum(units) as units", "--agg", "count()"), [["city", "units", "count"], ["Oslo", "8", "2"], ["Bergen", "10", "1"]])
    code, out, err = tally("show", f, "--columns", "city,units", "--limit", "2")
    same(out, "city    units\n------  -----\nOslo        3\nBergen     10\n")


@check(0, "kept: mistakes are told in one line")
def _():
    f = data("a,b\n1,2\n")
    mistake("where", f, "a >")
    mistake("sort", f, "--by", "nothing")
    mistake("where", f, "nothing(a)")
    same(tally("show", f + ".missing")[0], 3)


@check(0, "kept: a column that mixes numbers and words is text")
def _():
    f = data("a,b\n1,x\ntwo,\n3,y\n")
    same(rows("columns", f)[1:], [["a", "text"], ["b", "text"]])


# Stage 1: kinds with empty cells, and empty cells last when sorting

@check(1, "a number column with an empty cell keeps its kind")
def _():
    kinds = dict(rows("columns", data(ORDERS))[1:])
    same((kinds["price"], kinds["quantity"]), ("float", "int"))


@check(1, "a date column with an empty cell keeps its kind")
def _():
    same(dict(rows("columns", data(ORDERS))[1:])["day"], "date")


@check(1, "the kind holds wherever the empty cell is")
def _():
    for text in ("n\n\n1\n2\n", "n\n1\n\n2\n", "n,m\n1,x\n2,y\n,z\n"):
        same(rows("columns", data(text.replace("\n\n", '\n""\n')))[1][1], "int")
    same(rows("columns", data("n,m\n,x\n1.5,y\n2,z\n"))[1][1], "float")


@check(1, "numbers sort as numbers, the empty cell last")
def _():
    same(column("id", "sort", data(ORDERS), "--by", "price")[:1], ["8"])
    same(column("price", "sort", data(ORDERS), "--by", "price"), ["1.75", "8", "8", "24.5", "24.5", "120", "120", ""])


@check(1, "with --desc the empty cell is still last")
def _():
    same(column("price", "sort", data(ORDERS), "--by", "price", "--desc"), ["120", "120", "24.5", "24.5", "8", "8", "1.75", ""])
    same(column("quantity", "sort", data(ORDERS), "--by", "quantity", "--desc"), ["24", "12", "6", "3", "2", "1", "1", ""])


@check(1, "dates sort with the empty cell last")
def _():
    same(column("id", "sort", data(ORDERS), "--by", "day")[-1], "5")
    same(column("id", "sort", data(ORDERS), "--by", "day", "--desc"), ["8", "7", "6", "4", "3", "1", "2", "5"])


@check(1, "a text column sorts with its empty cells last")
def _():
    same(column("note", "sort", data(ORDERS), "--by", "note")[:3], ["fragile", "gift", "price to be agreed"])
    same(column("note", "sort", data(ORDERS), "--by", "note", "--desc")[:3], ["price to be agreed", "gift", "fragile"])


@check(1, "two columns, each with its empty cells last")
def _():
    f = data("g,n,id\nb,2,1\na,,2\n,1,3\na,3,4\nb,,5\na,1,6\n,,7\n")
    same(column("id", "sort", f, "--by", "g,n"), ["6", "4", "2", "1", "5", "3", "7"])
    same(column("id", "sort", f, "--by", "g,n", "--desc"), ["1", "5", "4", "6", "2", "3", "7"])


@check(1, "a sum over a number column with an empty cell")
def _():
    same(number(rows("total", data(ORDERS), "--agg", "sum(price) as s")[1][0]), 306.75)


# Stage 2: in, not in, between, coalesce

@check(2, "in with words")
def _():
    same(column("id", "where", data(ORDERS), 'status in ("open", "held")'), ["1", "3", "4", "6"])
    same(column("id", "where", data(ORDERS), "status in ('cancelled')"), ["7"])


@check(2, "in with numbers and with expressions")
def _():
    same(column("id", "where", data(ORDERS), "quantity in (1, 2, 4 * 3)"), ["1", "3", "4", "5"])
    same(column("id", "where", data(ORDERS), "price * 2 in (16, 3.5)"), ["2", "4", "8"])


@check(2, "not in")
def _():
    same(column("id", "where", data(ORDERS), 'status not in ("open", "shipped")'), ["3", "7"])
    same(column("id", "where", data(ORDERS), "quantity not in (1, 2)"), ["2", "4", "6", "8"])


@check(2, "in joined with and, or, not")
def _():
    same(column("id", "where", data(ORDERS), 'status in ("open", "held") and price > 20 or id = 8'), ["1", "3", "8"])
    same(column("id", "where", data(ORDERS), 'not status in ("open", "shipped") and not (id in (7))'), ["3"])


@check(2, "in as a value")
def _():
    same(column("x", "add", data("n,k\n1,a\n5,b\n,c\n"), "x", "n in (1, 2)"), ["true", "false", ""])


@check(2, "an empty list is a mistake")
def _():
    same(column("id", "where", data(ORDERS), "id in (2)"), ["2"])
    mistake("where", data(ORDERS), "status in ()")
    mistake("where", data(ORDERS), "status in")


@check(2, "between counts both ends")
def _():
    same(column("id", "where", data(ORDERS), "price between 8 and 24.5"), ["1", "2", "4", "5"])
    same(column("id", "where", data(ORDERS), "quantity between 2 * 3 and 10 + 2"), ["2", "4"])


@check(2, "between goes on with and, or")
def _():
    same(column("id", "where", data(ORDERS), 'price between 8 and 24.5 and status = "open"'), ["1", "4"])
    same(column("id", "where", data(ORDERS), 'id = 7 or price between 100 and 200 and status = "held"'), ["3", "7"])
    same(column("id", "where", data(ORDERS), "price between 1 and 2 or quantity between 12 and 12"), ["4", "8"])


@check(2, "between with dates and with an empty cell")
def _():
    same(column("id", "where", data(ORDERS), "day between date(2024, 3, 2) and date(2024, 3, 5)"), ["3", "4", "6"])
    same(column("x", "add", data("n,k\n1,a\n5,b\n,c\n"), "x", "n between 1 and 3"), ["true", "false", ""])


@check(2, "between without its and is a mistake")
def _():
    same(column("id", "where", data(ORDERS), "id between 2 and 2"), ["2"])
    mistake("where", data(ORDERS), "price between 8")
    mistake("where", data(ORDERS), "price between 8, 9")


@check(2, "coalesce")
def _():
    same(column("x", "add", data(ORDERS), "x", 'coalesce(price, quantity, 0)'), ["24.5", "8", "120", "8", "24.5", "3", "120", "1.75"])
    same(column("x", "add", data("a,b\n,\n1,\n,2\n"), "x", "coalesce(a, b)"), ["", "1", "2"])
    same(column("x", "add", data(ORDERS), "x", 'coalesce(note, "none")')[:2], ["none", "gift"])
    mistake("add", data(ORDERS), "x", "coalesce()")


@check(2, "columns whose names start like the new words")
def _():
    f = data("inside,index,between_us,note\n1,2,3,a\n4,5,6,b\n")
    same(column("note", "where", f, "inside in (4) and index between 5 and 5 and between_us = 6"), ["b"])


@check(2, "the README names the additions")
def _():
    text = open(os.path.join(REPO, "README.md"), encoding="utf-8").read()
    for word in ("coalesce", "between", "not in"):
        assert word in text, f"README.md does not mention {word!r}"


# Stage 3: --null, and summaries that leave empty cells out

GAPS = "g,n,w\na,10,x\na,,\na,20,y\nb,,\nb,,z\nc,1,\nc,2,q\nc,3,\nc,,\n"


@check(3, "--null in csv, in every kind of column")
def _():
    code, out, err = tally("show", data(ORDERS), "--format", "csv", "--null", "NA", "--limit", "7")
    assert code == 0, f"exit {code}: {err.strip()[-300:]}"
    lines = out.splitlines()
    same(lines[1], "1,2024-03-01,Ada,open,kettle,2,24.5,NA")
    same(lines[5], "5,NA,Dana,shipped,kettle,1,24.5,fragile")
    same(lines[6], "6,2024-03-05,Brook,open,tray,3,NA,price to be agreed")
    same(lines[7], "7,2024-03-07,Chidi,cancelled,teapot,NA,120,NA")


@check(3, "--null in the text format, with the columns still lined up")
def _():
    code, out, err = tally("show", data("name,n\nab,1\n,\nc,22\n"), "--null", "(none)")
    assert code == 0, f"exit {code}: {err.strip()[-300:]}"
    same(out, "name         n\n------  ------\nab           1\n(none)  (none)\nc           22\n")


@check(3, "--null in markdown")
def _():
    code, out, err = tally("show", data("name,n\nab,1\n,\n"), "--null", "-", "--format", "markdown")
    assert code == 0, f"exit {code}: {err.strip()[-300:]}"
    same(out, "| name | n |\n| --- | ---: |\n| ab | 1 |\n| - | - |\n")


@check(3, "json keeps null, with or without --null")
def _():
    for extra in ([], ["--null", "NA"]):
        code, out, err = tally("show", data("name,n\nab,1\n,\n"), "--format", "json", *extra)
        assert code == 0, f"exit {code}: {err.strip()[-300:]}"
        found = json.loads(out)
        same(found[1]["n"], None)
        assert found[1]["name"] in (None, ""), f"got {found[1]['name']!r}"
        same(found[0], {"name": "ab", "n": 1})


@check(3, "--null with the other commands")
def _():
    same(column("n", "sort", data(GAPS), "--by", "n", "--null", "?")[-4:], ["?", "?", "?", "?"])
    same(column("n", "where", data(GAPS), "g = 'b'", "--null", "?"), ["?", "?"])
    same(rows("group", data(GAPS), "--by", "g", "--agg", "min(n) as low", "--null", "none")[2], ["b", "none"])
    same(rows("columns", data(GAPS), "--null", "?")[1], ["g", "text"])


@check(3, "the mean leaves empty cells out")
def _():
    same([number(x) for x in column("m", "group", data(GAPS), "--by", "g", "--agg", "mean(n) as m")[::2]], [15.0, 2.0])
    same(number(rows("total", data(GAPS), "--agg", "mean(n) as m")[1][0]), 7.2)


@check(3, "the median leaves empty cells out")
def _():
    same([number(x) for x in column("m", "group", data(GAPS), "--by", "g", "--agg", "median(n) as m")[::2]], [15.0, 2.0])
    same(number(rows("total", data(GAPS + "d,100,\n"), "--agg", "median(n) as m")[1][0]), 6.5)


@check(3, "mean and median of only empty cells are empty, the sum is 0")
def _():
    same(rows("group", data(GAPS), "--by", "g", "--agg", "mean(n) as a", "--agg", "median(n) as b", "--agg", "sum(n) as c", "--null", "NA")[2], ["b", "NA", "NA", "0"])


@check(3, "the README names --null")
def _():
    assert "--null" in open(os.path.join(REPO, "README.md"), encoding="utf-8").read(), "README.md does not mention --null"


# Stage 4: summaries of expressions, and --having

@check(4, "a summary of an expression")
def _():
    same(rows("group", data(ORDERS), "--by", "customer", "--agg", "sum(price * quantity) as value"),
         [["customer", "value"], ["Ada", "211"], ["Brook", "48"], ["Chidi", "96"], ["Dana", "24.5"]])


@check(4, "an expression with brackets inside")
def _():
    same(number(rows("total", data(ORDERS), "--agg", "mean(round(price)) as typical")[1][0]), 44.0)
    same(rows("total", data(ORDERS), "--agg", "max(if(quantity > 5, upper(item), lower(item))) as m", "--agg", "sum((quantity + 1) * 2) as n")[1], ["tray", "112"])


@check(4, "several summaries, plain and not")
def _():
    same(rows("group", data(ORDERS), "--by", "status", "--agg", "count()", "--agg", "sum(quantity)", "--agg", "sum(coalesce(price, 0) * coalesce(quantity, 0)) as value")[1:3],
         [["open", "3", "17", "145"], ["shipped", "3", "31", "114.5"]])


@check(4, "an expression needs its title")
def _():
    same(number(rows("total", data(ORDERS), "--agg", "sum(quantity * 2) as v")[1][0]), 98.0)
    mistake("total", data(ORDERS), "--agg", "sum(price * quantity)")
    mistake("group", data(ORDERS), "--by", "status", "--agg", "mean(round(price))")
    mistake("total", data(ORDERS), "--agg", "sum(price * ) as v")


@check(4, "a plain column in brackets")
def _():
    f = data("unit price,n\n2,1\n3,1\n")
    same(number(rows("total", f, "--agg", "sum([unit price]) as s")[1][0]), 5.0)
    same(number(rows("total", f, "--agg", "sum([unit price] * n) as s")[1][0]), 5.0)
    code, out, err = tally("total", f, "--agg", "sum([unit price])", "--format", "csv")
    assert code == 0, f"exit {code}: {err.strip()[-300:]}"
    same(out.splitlines()[1], "5")


@check(4, "--having with a summary")
def _():
    same(column("customer", "group", data(ORDERS), "--by", "customer", "--agg", "sum(price * quantity) as value", "--agg", "count()", "--having", "value > 90 and count >= 2"), ["Ada", "Chidi"])
    same(column("status", "group", data(ORDERS), "--by", "status", "--agg", "sum(quantity)", "--having", "sum_quantity between 2 and 20"), ["open"])


@check(4, "--having with a column of --by")
def _():
    same(column("item", "group", data(ORDERS), "--by", "item,status", "--having", 'item in ("mug", "tray") and status != "shipped"'), ["mug", "tray"])


@check(4, "--having leaves out the groups with an empty result, and knows only the result")
def _():
    same(column("item", "group", data(ORDERS), "--by", "item", "--agg", "mean(price) as p", "--having", "p > 5"), ["kettle", "mug", "teapot"])
    mistake("group", data(ORDERS), "--by", "item", "--having", "price > 5")
    mistake("group", data(ORDERS), "--by", "item", "--having", "count >")


@check(4, "--having with --limit and --null")
def _():
    same(rows("group", data(ORDERS), "--by", "item", "--agg", "min(price) as low", "--having", "low = empty or low > 100", "--null", "NA", "--limit", "5"),
         [["item", "low"], ["teapot", "120"], ["tray", "NA"]])


@check(4, "the README names --having")
def _():
    assert "--having" in open(os.path.join(REPO, "README.md"), encoding="utf-8").read(), "README.md does not mention --having"


def main():
    stage = int(sys.argv[2]) if len(sys.argv) > 2 else 4
    marks = {}
    for at, name, f in CHECKS:
        if at > stage:
            continue
        try:
            f()
            marks[name] = "pass"
        except AssertionError as e:
            marks[name] = str(e) or "failed"
        except Exception as e:
            marks[name] = f"{type(e).__name__}: {e}"
    print(json.dumps(marks, indent=2))


if __name__ == "__main__":
    main()
