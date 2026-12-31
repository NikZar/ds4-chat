"""The ways a table is written out. Each module has  write(table) -> str."""

from . import csv_format, json_format, markdown_format, text_format

FORMATS = {
    "text": text_format.write,
    "csv": csv_format.write,
    "json": json_format.write,
    "markdown": markdown_format.write,
}


def write(table, name):
    return FORMATS[name](table)
