import csv
import io

from ..values import show


def write(table):
    out = io.StringIO()
    writer = csv.writer(out, lineterminator="\n")
    writer.writerow(table.columns)
    for row in table.rows:
        writer.writerow([show(cell) for cell in row])
    return out.getvalue()
