import datetime
import unittest

from tally.errors import ColumnError, ExpressionError
from tally.evaluate import Expression
from tally.parser import columns_used, parse


def value(text, **record):
    return Expression(text).value(record)


class ParserTests(unittest.TestCase):
    def test_precedence(self):
        self.assertEqual(parse("1 + 2 * 3"), ("binary", "+", ("number", 1), ("binary", "*", ("number", 2), ("number", 3))))
        self.assertEqual(parse("not a or b")[0], "or")

    def test_errors_say_where(self):
        with self.assertRaises(ExpressionError) as caught:
            parse("price >")
        self.assertIn("character 8", str(caught.exception))
        with self.assertRaises(ExpressionError):
            parse("1 < 2 < 3")
        with self.assertRaises(ExpressionError):
            parse("")

    def test_columns_used(self):
        self.assertEqual(columns_used(parse("round(price * [unit count], 1) > price")), ["price", "unit count"])


class EvaluateTests(unittest.TestCase):
    def test_arithmetic(self):
        self.assertEqual(value("price * 2 + 1", price=4), 9)
        self.assertEqual(value("7 % 4"), 3)
        self.assertEqual(value("-price", price=2.5), -2.5)
        with self.assertRaises(ExpressionError):
            value("1 / 0")

    def test_empty_cells(self):
        self.assertIsNone(value("price + 1", price=None))
        self.assertTrue(value("price = empty", price=None))
        self.assertTrue(value("price != empty", price=3))
        self.assertFalse(Expression("price > 1").holds({"price": None}))

    def test_logic(self):
        self.assertTrue(value("a > 1 and b = 'x'", a=2, b="x"))
        self.assertFalse(value("a > 1 and b = 'x'", a=2, b="y"))
        self.assertTrue(value("not (a > 1) or true", a=2))

    def test_functions(self):
        self.assertEqual(value("round(2.5)"), 3)
        self.assertEqual(value("round(1.005, 2)"), 1.01)
        self.assertEqual(value("upper(name)", name="ada"), "ADA")
        self.assertEqual(value("substr('kettle', 2, 3)"), "ett")
        self.assertEqual(value("year(day)", day=datetime.date(2024, 3, 1)), 2024)
        self.assertEqual(value("if(q > 5, 'many', 'few')", q=6), "many")
        self.assertEqual(value("concat(a, '-', b)", a=1, b=None), "1-")

    def test_unknown_things(self):
        with self.assertRaises(ColumnError):
            value("nothing + 1", price=1)
        with self.assertRaises(ExpressionError):
            value("nothing(1)")
        with self.assertRaises(ExpressionError):
            value("round()")


if __name__ == "__main__":
    unittest.main()
