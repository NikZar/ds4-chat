"""The command line:  python3 -m tally COMMAND FILE [options]

    columns   the columns of a file and their kinds
    show      the rows, or some columns of them
    where     the rows for which an expression is true
    sort      the rows in order
    add       a new column worked out from the others
    group     one row for each value of some columns, with summaries
    total     summaries of the whole file, as one row
"""

import argparse
import sys

from . import __version__
from .aggregate import Summary
from .errors import TallyError
from .evaluate import Expression
from .formats import FORMATS, write
from .table import Table, kind_of_values


def _names(text):
    """'a, b,c' as ['a', 'b', 'c']."""
    return [part.strip() for part in text.split(",") if part.strip()]


def _common(parser):
    parser.add_argument("file", help="a CSV file whose first line names the columns")
    parser.add_argument("--format", choices=sorted(FORMATS), default="text", help="how to write the result (default: text)")
    parser.add_argument("--limit", type=int, default=None, metavar="N", help="write only the first N rows")
    parser.add_argument("--delimiter", default=",", help="what separates the cells in the file (default: a comma)")


def build_parser():
    parser = argparse.ArgumentParser(prog="tally", description="Small questions asked of CSV files.")
    parser.add_argument("--version", action="version", version=f"tally {__version__}")
    commands = parser.add_subparsers(dest="command", required=True, metavar="COMMAND")

    p = commands.add_parser("columns", help="the columns of a file and their kinds")
    _common(p)

    p = commands.add_parser("show", help="the rows, or some columns of them")
    _common(p)
    p.add_argument("--columns", default=None, metavar="A,B", help="only these columns, in this order")

    p = commands.add_parser("where", help="the rows for which an expression is true")
    _common(p)
    p.add_argument("expression", help="such as  'price > 10 and status = \"open\"'")
    p.add_argument("--columns", default=None, metavar="A,B", help="only these columns, in this order")

    p = commands.add_parser("sort", help="the rows in order")
    _common(p)
    p.add_argument("--by", required=True, metavar="A,B", help="the columns to order by, the first counting most")
    p.add_argument("--desc", action="store_true", help="largest first")

    p = commands.add_parser("add", help="a new column worked out from the others")
    _common(p)
    p.add_argument("name", help="the name of the new column")
    p.add_argument("expression", help="such as  'price * quantity'")

    p = commands.add_parser("group", help="one row for each value of some columns, with summaries")
    _common(p)
    p.add_argument("--by", required=True, metavar="A,B", help="the columns whose values make the groups")
    p.add_argument("--agg", action="append", default=[], metavar="SUMMARY", help="such as  'sum(price) as total'; can be given more than once")

    p = commands.add_parser("total", help="summaries of the whole file, as one row")
    _common(p)
    p.add_argument("--agg", action="append", default=[], metavar="SUMMARY", help="such as  'mean(price)'; can be given more than once")
    return parser


def run_columns(table, args):
    return Table(["column", "kind"], ["text", "text"], [[name, kind] for name, kind in zip(table.columns, table.kinds)])


def run_show(table, args):
    return table.select(_names(args.columns)) if args.columns else table


def run_where(table, args):
    expression = Expression(args.expression)
    result = table.where(expression.holds)
    return result.select(_names(args.columns)) if args.columns else result


def run_sort(table, args):
    return table.sort(_names(args.by), descending=args.desc)


def run_add(table, args):
    expression = Expression(args.expression)
    cells = [expression.value(record) for record in table.records()]
    return table.with_column(args.name, kind_of_values(cells), cells)


def _summaries(args):
    summaries = [Summary(text) for text in args.agg] or [Summary("count()")]
    titles = [s.title for s in summaries]
    if len(set(titles)) != len(titles):
        raise TallyError("two summaries have the same title; give one of them another with 'as'")
    return summaries


def run_group(table, args):
    by = _names(args.by)
    summaries = _summaries(args)
    rows = []
    for key, part in table.groups(by):
        rows.append(key + [s.of(part) for s in summaries])
    columns = by + [s.title for s in summaries]
    kinds = [table.kind(name) for name in by]
    for i in range(len(summaries)):
        kinds.append(kind_of_values(row[len(by) + i] for row in rows))
    return Table(columns, kinds, rows)


def run_total(table, args):
    summaries = _summaries(args)
    row = [s.of(table) for s in summaries]
    return Table([s.title for s in summaries], [kind_of_values([cell]) for cell in row], [row])


COMMANDS = {
    "columns": run_columns,
    "show": run_show,
    "where": run_where,
    "sort": run_sort,
    "add": run_add,
    "group": run_group,
    "total": run_total,
}


def main(argv=None, out=None):
    out = out or sys.stdout
    args = build_parser().parse_args(argv)
    try:
        if args.limit is not None and args.limit < 0:
            raise TallyError("--limit cannot be negative")
        table = Table.from_file(args.file, args.delimiter)
        result = COMMANDS[args.command](table, args)
        if args.limit is not None:
            result = result.head(args.limit)
        out.write(write(result, args.format))
    except TallyError as e:
        print(f"tally: {e}", file=sys.stderr)
        return e.exit_code
    return 0
