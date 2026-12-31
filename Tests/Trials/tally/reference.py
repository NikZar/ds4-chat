"""The exercise solved, one stage at a time: used only to prove the grader.

    python3 reference.py REPO STAGE     changes REPO from stage STAGE-1 to stage STAGE

The agent never sees this file: only `start/` is copied into the folder it works in.
"""

import pathlib
import sys


def edit(repo, name, pairs):
    path = pathlib.Path(repo) / name
    text = path.read_text()
    for old, new in pairs:
        assert text.count(old) == 1, (name, old[:60], text.count(old))
        text = text.replace(old, new)
    path.write_text(text)


def stage1(repo):
    edit(repo, "tally/values.py", [(
        '    if a == "empty":\n        return b\n',
        '    if a == "empty":\n        return b\n    if b == "empty":\n        return a\n')])
    edit(repo, "tally/table.py", [(
        '''        picked = [self.index(n) for n in names]

        def key(row):
            return [values.order_key(row[i]) for i in picked]

        return Table(self.columns, self.kinds, sorted(self.rows, key=key, reverse=descending))
''',
        '''        picked = [self.index(n) for n in names]
        rows = list(self.rows)
        # The column that counts least first: each pass keeps the order of the rows it finds equal.
        for i in reversed(picked):
            present = [row for row in rows if row[i] is not None and row[i] != ""]
            missing = [row for row in rows if row[i] is None or row[i] == ""]
            present.sort(key=lambda row: values.order_key(row[i]), reverse=descending)
            rows = present + missing
        return Table(self.columns, self.kinds, rows)
''')])


def stage2(repo):
    edit(repo, "tally/parser.py", [(
        '''        left = self.sum()
        if self.token.is_op(*COMPARISONS):''',
        '''        left = self.sum()
        after = self.tokens[self.at + 1] if self.at + 1 < len(self.tokens) else self.token
        if self.token.is_word("in") or (self.token.is_word("not") and after.is_word("in")):
            negated = self.token.is_word("not")
            if negated:
                self.advance()
            self.advance()
            self.expect_op("(")
            items = []
            while True:
                items.append(self.sum())
                if self.token.is_op(","):
                    self.advance()
                    continue
                self.expect_op(")")
                break
            node = ("in", left, items)
            return ("not", node) if negated else node
        if self.token.is_word("between"):
            self.advance()
            low = self.sum()
            if not self.token.is_word("and"):
                self.fail("expected 'and' after the first value of 'between'")
            self.advance()
            return ("between", left, low, self.sum())
        if self.token.is_op(*COMPARISONS):'''), (
        '''        elif node[0] == "call":
            for a in node[2]:
                walk(a)
''',
        '''        elif node[0] == "call":
            for a in node[2]:
                walk(a)
        elif node[0] == "in":
            walk(node[1])
            for a in node[2]:
                walk(a)
''')])
    edit(repo, "tally/evaluate.py", [(
        '''    if what == "compare":''',
        '''    if what == "in":
        left = _value(node[1], record)
        items = [_value(a, record) for a in node[2]]
        if left is None:
            return None
        return any(item is not None and _compare("=", left, item) for item in items)
    if what == "between":
        left, low, high = (_value(part, record) for part in node[1:])
        if left is None or low is None or high is None:
            return None
        return _compare(">=", left, low) and _compare("<=", left, high)
    if what == "compare":''')])
    edit(repo, "tally/functions.py", [(
        '''@function("if", 3, 3, passes_empty=False)''',
        '''@function("coalesce", 1, None, passes_empty=False)
def _coalesce(*xs):
    return next((x for x in xs if x is not None and x != ""), None)


@function("if", 3, 3, passes_empty=False)''')])
    edit(repo, "README.md", [(
        "- `+ - * / %`, comparisons `= != < <= > >=`, and `and`, `or`, `not`.\n",
        "- `+ - * / %`, comparisons `= != < <= > >=`, and `and`, `or`, `not`.\n"
        "- `x in (a, b)`, `x not in (a, b)` and `x between low and high`, both ends included.\n"), (
        "`if(test, yes, no)` `is_empty(x)` |", "`if(test, yes, no)` `is_empty(x)` `coalesce(a, b, ...)` |")])


def stage3(repo):
    edit(repo, "tally/aggregate.py", [(
        "        if cell is None:\n            found.append(0)\n        elif is_number(cell):",
        "        if cell is None:\n            continue\n        if is_number(cell):")])
    edit(repo, "tally/formats/__init__.py", [(
        "def write(table, name):\n    return FORMATS[name](table)",
        '''def write(table, name, null=""):
    if name != "json" and null != "":
        from ..table import Table
        rows = [[null if cell is None or cell == "" else cell for cell in row] for row in table.rows]
        shown = Table(table.columns, table.kinds, rows)
        return FORMATS[name](shown)
    return FORMATS[name](table)''')])
    edit(repo, "tally/cli.py", [(
        '''    parser.add_argument("--delimiter",''',
        '''    parser.add_argument("--null", default="", metavar="TEXT", help="what to write in place of an empty cell")
    parser.add_argument("--delimiter",'''), (
        "out.write(write(result, args.format))", "out.write(write(result, args.format, args.null))")])
    edit(repo, "README.md", [(
        "`--limit N` and `--delimiter`.", "`--limit N`, `--delimiter` and `--null TEXT`,\nthe text written in place of an empty cell (in json an empty cell stays null).")])


def stage4(repo):
    edit(repo, "tally/aggregate.py", [(
        '''        m = _SPEC.match(text)
        if not m:
            raise TallyError(f"cannot read the summary {text!r}; write it as  sum(price)  or  sum(price) as total")
        self.name, self.column, title = m.group(1), m.group(2), m.group(3)
''',
        '''        m = _OUTER.match(text)
        if not m:
            raise TallyError(f"cannot read the summary {text!r}; write it as  sum(price)  or  sum(price) as total")
        self.name, self.column, title = m.group(1), m.group(2).strip(), m.group(3)
        self.expression = None
        if self.column.startswith("[") and self.column.endswith("]") and "]" not in self.column[1:-1]:
            self.column = self.column[1:-1].strip()
        elif self.column and not _PLAIN.match(self.column):
            if not title:
                raise TallyError(f"the summary {text!r} needs a title: add  as TITLE")
            from .evaluate import Expression
            self.expression = Expression(self.column)
'''), (
        '''        return SUMMARIES[self.name](table.column(self.column))''',
        '''        if self.expression is not None:
            return SUMMARIES[self.name]([self.expression.value(record) for record in table.records()])
        return SUMMARIES[self.name](table.column(self.column))'''), (
        '''class Summary:''',
        '''_OUTER = re.compile(r"\\s*([a-z_]+)\\s*\\((.*)\\)\\s*(?:as\\s+([A-Za-z_][A-Za-z_0-9]*))?\\s*\\Z", re.S)
_PLAIN = re.compile(r"[A-Za-z_][A-Za-z_0-9]*\\Z")


class Summary:''')])
    edit(repo, "tally/cli.py", [(
        '''    return Table(columns, kinds, rows)


def run_total''',
        '''    result = Table(columns, kinds, rows)
    if args.having:
        result = result.where(Expression(args.having).holds)
    return result


def run_total'''), (
        '''can be given more than once")

    p = commands.add_parser("total"''',
        '''can be given more than once")
    p.add_argument("--having", default=None, metavar="EXPRESSION", help="keep only the groups for which this is true")

    p = commands.add_parser("total"''')])
    edit(repo, "README.md", [(
        "`first`, `last`. `count()`",
        "`first`, `last`. In place of a column a summary takes an expression, and then `as TITLE` is required:\n"
        "`sum(price * quantity) as value`. `group --having EXPRESSION` keeps the groups for which an expression\n"
        "over the result is true. `count()`")])


if __name__ == "__main__":
    {"1": stage1, "2": stage2, "3": stage3, "4": stage4}[sys.argv[2]](sys.argv[1])
