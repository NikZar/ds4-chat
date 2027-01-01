import datetime
import unittest

from folio.config import parse_config
from folio.errors import FolioError
from folio.fields import split_page
from folio.page import make_page
from folio.text import feed_date, long_date, slug, title_from_name


class FieldTests(unittest.TestCase):
    def test_fields_and_body(self):
        fields, body, line = split_page("---\ntitle: One\ntags: a, b c,, d\n---\nText\n", "pages/one.md")
        self.assertEqual(fields["title"].value, "One")
        self.assertEqual(fields["tags"].value, ["a", "b c", "d"])
        self.assertEqual((body, line), ("Text\n", 5))

    def test_page_without_fields(self):
        fields, body, line = split_page("Text\n", "pages/one.md")
        self.assertEqual((fields, body, line), ({}, "Text\n", 1))

    def test_value_with_a_colon(self):
        fields, _, _ = split_page("---\ntitle: Soup: the basics\n---\n", "pages/one.md")
        self.assertEqual(fields["title"].value, "Soup: the basics")

    def test_mistakes_say_where(self):
        cases = [
            ("---\ntitel: One\n---\n", "pages/one.md:2: there is no field 'titel'"),
            ("---\n\ndate: 1 March\n---\n", "pages/one.md:3: date: a date is written 2024-03-31"),
            ("---\ndate: 2024-02-30\n---\n", "pages/one.md:2: date: there is no day 2024-02-30"),
            ("---\nfeed: maybe\n---\n", "pages/one.md:2: feed: write yes or no"),
            ("---\ntitle: One\ntitle: Two\n---\n", "pages/one.md:3: the field 'title' is given twice"),
            ("---\ntitle: One\n", "pages/one.md:1: the fields at the top are not closed"),
        ]
        for text, wanted in cases:
            with self.assertRaises(FolioError) as caught:
                split_page(text, "pages/one.md")
            self.assertTrue(str(caught.exception).startswith(wanted), str(caught.exception))


class PageTests(unittest.TestCase):
    def test_name_and_output(self):
        page = make_page("pages/bread/rye-loaf.md", "Text", {})
        self.assertEqual((page.name, page.output, page.title), ("bread/rye-loaf", "bread/rye-loaf.html", "Rye loaf"))

    def test_defaults(self):
        defaults = parse_config("[defaults]\nauthors = The editors\ntemplate = plain\n").defaults
        page = make_page("pages/one.md", "---\nauthors: Ilse\n---\n", defaults)
        self.assertEqual(page.authors, ["The editors", "Ilse"])
        self.assertEqual(page.template, "plain")

    def test_a_value_takes_the_place_of_the_default(self):
        defaults = parse_config("[defaults]\ntemplate = plain\n").defaults
        page = make_page("pages/one.md", "---\ntemplate: wide\n---\n", defaults)
        self.assertEqual(page.template, "wide")

    def test_only_dated_pages_are_in_the_feed(self):
        self.assertFalse(make_page("pages/a.md", "", {}).in_feed)
        self.assertTrue(make_page("pages/a.md", "---\ndate: 2024-03-01\n---\n", {}).in_feed)
        self.assertFalse(make_page("pages/a.md", "---\ndate: 2024-03-01\nfeed: no\n---\n", {}).in_feed)


class ConfigTests(unittest.TestCase):
    def test_options(self):
        config = parse_config("# a comment\ntitle = One = two\naddress = https://example.org/\nfeed_items = 3\n")
        self.assertEqual((config.title, config.address, config.feed_items), ("One = two", "https://example.org", 3))
        self.assertEqual(config.order, "newest")

    def test_mistakes_say_where(self):
        cases = [
            ("colour = red\n", "folio.conf:1: there is no option 'colour'"),
            ("title = a\nfeed_items = 0\n", "folio.conf:2: feed_items: write a whole number, 1 or more"),
            ("order = random\n", "folio.conf:1: order: write newest or title"),
            ("address = example.org\n", "folio.conf:1: address: an address starts with"),
            ("[pages]\n", "folio.conf:1: there is no section [pages]"),
            ("[defaults]\ndate = soon\n", "folio.conf:2: date: a date is written"),
        ]
        for text, wanted in cases:
            with self.assertRaises(FolioError) as caught:
                parse_config(text)
            self.assertTrue(str(caught.exception).startswith(wanted), str(caught.exception))


class TextTests(unittest.TestCase):
    def test_slug(self):
        self.assertEqual(slug("Crème brûlée, 2 ways"), "creme-brulee-2-ways")
        self.assertEqual(slug("  slow   food "), "slow-food")
        self.assertEqual(slug("?!"), "")

    def test_title_from_name(self):
        self.assertEqual(title_from_name("bread/rye_loaf-two"), "Rye loaf two")

    def test_dates(self):
        day = datetime.date(2024, 3, 1)
        self.assertEqual(long_date(day), "1 March 2024")
        self.assertEqual(feed_date(day), "Fri, 01 Mar 2024 00:00:00 +0000")


if __name__ == "__main__":
    unittest.main()
