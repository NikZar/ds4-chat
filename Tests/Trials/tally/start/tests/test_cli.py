import json
import unittest

from tests.helpers import csv_file, run

SALES = "city,day,units,price\nOslo,2024-01-02,3,2.5\nBergen,2024-01-02,10,4\nOslo,2024-01-03,5,2.5\n"


class CommandTests(unittest.TestCase):
    def setUp(self):
        self.path = csv_file(self, SALES)

    def test_columns(self):
        code, out = run("columns", self.path, "--format", "csv")
        self.assertEqual(code, 0)
        self.assertEqual(out, "column,kind\ncity,text\nday,date\nunits,int\nprice,float\n")

    def test_where_and_columns(self):
        code, out = run("where", self.path, "units * price > 10", "--columns", "city,units", "--format", "csv")
        self.assertEqual(out, "city,units\nBergen,10\nOslo,5\n")

    def test_sort(self):
        code, out = run("sort", self.path, "--by", "units", "--desc", "--format", "csv")
        self.assertEqual([line.split(",")[2] for line in out.splitlines()[1:]], ["10", "5", "3"])

    def test_add(self):
        code, out = run("add", self.path, "value", "units * price", "--format", "json")
        self.assertEqual([r["value"] for r in json.loads(out)], [7.5, 40, 12.5])

    def test_group(self):
        code, out = run("group", self.path, "--by", "city", "--agg", "sum(units) as units", "--agg", "count()", "--format", "csv")
        self.assertEqual(out, "city,units,count\nOslo,8,2\nBergen,10,1\n")

    def test_total(self):
        code, out = run("total", self.path, "--agg", "mean(units)", "--format", "csv")
        self.assertEqual(out, "mean_units\n6\n")

    def test_text_format(self):
        code, out = run("show", self.path, "--columns", "city,units", "--limit", "2")
        self.assertEqual(out, "city    units\n------  -----\nOslo        3\nBergen     10\n")

    def test_markdown_format(self):
        code, out = run("show", self.path, "--columns", "city,units", "--limit", "1", "--format", "markdown")
        self.assertEqual(out, "| city | units |\n| --- | ---: |\n| Oslo | 3 |\n")

    def test_mistakes(self):
        self.assertEqual(run("where", self.path, "units >")[0], 2)
        self.assertEqual(run("sort", self.path, "--by", "nothing")[0], 2)
        self.assertEqual(run("show", self.path + ".missing")[0], 3)


if __name__ == "__main__":
    unittest.main()
