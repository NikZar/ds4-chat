import datetime
import unittest

from tally import values


class KindTests(unittest.TestCase):
    def test_kind_of_text(self):
        self.assertEqual(values.kind_of_text("12"), "int")
        self.assertEqual(values.kind_of_text("-1.5"), "float")
        self.assertEqual(values.kind_of_text("2024-02-29"), "date")
        self.assertEqual(values.kind_of_text("2023-02-29"), "text")
        self.assertEqual(values.kind_of_text("yes"), "bool")
        self.assertEqual(values.kind_of_text(" "), "empty")

    def test_column_kinds(self):
        self.assertEqual(values.kind_of_column(["1", "2"]), "int")
        self.assertEqual(values.kind_of_column(["1", "2.5"]), "float")
        self.assertEqual(values.kind_of_column(["1", "x"]), "text")
        self.assertEqual(values.kind_of_column(["", ""]), "text")

    def test_convert_and_show(self):
        self.assertEqual(values.convert("7", "int"), 7)
        self.assertIsNone(values.convert("", "int"))
        self.assertEqual(values.convert("2024-03-01", "date"), datetime.date(2024, 3, 1))
        self.assertEqual(values.show(2.0), "2")
        self.assertEqual(values.show(2.5), "2.5")
        self.assertEqual(values.show(None), "")
        self.assertEqual(values.show(True), "true")


if __name__ == "__main__":
    unittest.main()
