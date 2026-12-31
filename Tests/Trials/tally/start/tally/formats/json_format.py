import datetime
import json


def _plain(value):
    if isinstance(value, datetime.date):
        return value.isoformat()
    if isinstance(value, float) and value == int(value) and abs(value) < 1e15:
        return int(value)
    return value


def write(table):
    """A list of objects, one for each row. An empty cell is null."""
    records = [{name: _plain(cell) for name, cell in zip(table.columns, row)} for row in table.rows]
    return json.dumps(records, indent=2, ensure_ascii=False) + "\n"
