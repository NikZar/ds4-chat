# tally

Small questions asked of CSV files, from the command line. Python 3 and nothing else.

    python3 -m tally COMMAND FILE [options]

The first line of the file names the columns. Each column has a kind, found by looking at its cells:
`bool`, `int`, `float`, `date` (written 2024-03-31) or `text`. An empty cell is empty in every kind.

## Commands

| Command | What it gives |
| --- | --- |
| `columns FILE` | The columns and their kinds |
| `show FILE [--columns A,B]` | The rows, or some columns of them |
| `where FILE EXPRESSION [--columns A,B]` | The rows for which the expression is true |
| `sort FILE --by A,B [--desc]` | The rows in order |
| `add FILE NAME EXPRESSION` | A new column worked out from the others |
| `group FILE --by A,B [--agg SUMMARY]...` | One row for each value of the columns, with summaries |
| `total FILE [--agg SUMMARY]...` | Summaries of the whole file, as one row |

Every command takes `--format text|csv|json|markdown` (text is the default), `--limit N` and `--delimiter`.

A mistake in what was asked is told in one line starting with `tally:` and ends with exit code 2;
a file that cannot be read as a table ends with 3.

## Expressions

    price * quantity >= 100 and not (status = "held")

- Columns by name; a name with spaces goes in brackets: `[unit price]`.
- Numbers, strings in single or double quotes, `true`, `false`, `empty`.
- `+ - * / %`, comparisons `= != < <= > >=`, and `and`, `or`, `not`.
- An empty cell makes the result empty, and an empty result of `where` leaves the row out.
  `x = empty` and `x != empty` are the comparisons that answer for an empty cell.

### Functions

| Kind | Functions |
| --- | --- |
| Numbers | `abs(x)` `round(x, places)` `floor(x)` `ceil(x)` `sqrt(x)` `least(a, b, ...)` `greatest(a, b, ...)` `number(text)` |
| Text | `upper(s)` `lower(s)` `trim(s)` `length(s)` `text(x)` `contains(s, piece)` `starts(s, piece)` `ends(s, piece)` `replace(s, old, new)` `substr(s, start, count)` `concat(a, b, ...)` |
| Dates | `year(d)` `month(d)` `day(d)` `weekday(d)` `date(y, m, d)` `days_between(a, b)` `add_days(d, n)` |
| Choices | `if(test, yes, no)` `is_empty(x)` |

## Summaries

Written `NAME(COLUMN)` or `NAME(COLUMN) as TITLE`: `sum`, `mean`, `median`, `min`, `max`, `count`, `distinct`,
`first`, `last`. `count()` with no column counts the rows. Without `as`, the title is `NAME_COLUMN`.

## Tests

    python3 -m unittest discover -s tests
