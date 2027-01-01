import unittest

from folio import blocks
from folio.config import Config
from folio.errors import FolioError
from folio.links import Linker, links_of
from folio.page import make_page
from folio.site import Site
from folio.urls import Elsewhere, Place


def small_site(text):
    """A site of two pages: guide/first has this text, and the other is called second."""
    pages = [make_page("pages/guide/first.md", text, {}),
             make_page("pages/second.md", "---\ntitle: Salt & water\n---\n", {})]
    return Site("", Config(), pages)


def html(text, place=None):
    site = small_site(text)
    page = site.find("guide/first")
    return blocks.render(page.blocks, Linker(site, page, place or Place(page.output)))


class BlockTests(unittest.TestCase):
    def test_headings_are_read_with_their_level(self):
        found = blocks.parse("# One\n\n### Three ###\n#no\n", "x.md")
        self.assertEqual([(b.kind, b.level) for b in found], [("heading", 1), ("heading", 3), ("paragraph", None)])
        self.assertEqual(found[1].content, "Three")

    def test_paragraphs(self):
        self.assertEqual(html("one\ntwo\n\nthree\n"), "<p>one\ntwo</p>\n<p>three</p>\n")

    def test_lists(self):
        self.assertEqual(html("- a\n- b\n  more\n"), "<ul>\n<li>a</li>\n<li>b\nmore</li>\n</ul>\n")
        self.assertEqual(html("1. a\n2. b\n"), "<ol>\n<li>a</li>\n<li>b</li>\n</ol>\n")

    def test_code_is_kept(self):
        self.assertEqual(html("```\na < b\n\n**c**\n```\n"), "<pre><code>a &lt; b\n\n**c**</code></pre>\n")

    def test_code_not_closed(self):
        with self.assertRaises(FolioError) as caught:
            html("text\n\n```\ncode\n")
        self.assertEqual(caught.exception.line, 3)

    def test_quote_and_rule(self):
        self.assertEqual(html("> a\n> b\n\n---\n"), "<blockquote>\n<p>a\nb</p>\n</blockquote>\n<hr>\n")

    def test_table(self):
        self.assertEqual(html("| a | b | c |\n| --- | ---: | :---: |\n| [[second\\|x]] | 1 \\| 2 |\n"), (
            '<table>\n<tr><th>a</th><th style="text-align: right">b</th><th style="text-align: center">c</th></tr>\n'
            '<tr><td><a href="../second.html">x</a></td><td style="text-align: right">1 | 2</td>'
            '<td style="text-align: center"></td></tr>\n</table>\n'))

    def test_bars_alone_are_not_a_table(self):
        self.assertEqual(html("| a | b |\nand more\n"), "<p>| a | b |\nand more</p>\n")

    def test_line_of_a_link_in_a_table(self):
        with self.assertRaises(FolioError) as caught:
            html("text\n\n| a |\n| --- |\n| b |\n| [[third]] |\n")
        self.assertEqual(caught.exception.line, 6)

    def test_lines_are_those_of_the_file(self):
        page = make_page("pages/a.md", "---\ntitle: A\n---\n\none\n\n- two\n", {})
        self.assertEqual([b.line for b in page.blocks], [5, 7])


class InlineTests(unittest.TestCase):
    def test_marks(self):
        self.assertEqual(html("**a** *b* `c*d*`"), "<p><strong>a</strong> <em>b</em> <code>c*d*</code></p>\n")

    def test_marks_inside_marks(self):
        self.assertEqual(html("**a *b* c**"), "<p><strong>a <em>b</em> c</strong></p>\n")

    def test_everything_else_is_escaped(self):
        self.assertEqual(html('<b> & "x"'), "<p>&lt;b&gt; &amp; &quot;x&quot;</p>\n")

    def test_backslash(self):
        self.assertEqual(html(r"\*a\*"), "<p>*a*</p>\n")

    def test_links_to_pages(self):
        self.assertEqual(html("[[second]]"), '<p><a href="../second.html">Salt &amp; water</a></p>\n')
        self.assertEqual(html("[[second|the *other*]]"), '<p><a href="../second.html">the <em>other</em></a></p>\n')

    def test_addresses(self):
        self.assertEqual(html("[a](https://example.org/x)"), '<p><a href="https://example.org/x">a</a></p>\n')
        self.assertEqual(html("![a loaf](pictures/loaf.png)"), '<p><img src="../pictures/loaf.png" alt="a loaf"></p>\n')

    def test_links_in_another_place(self):
        place = Elsewhere("https://example.org")
        self.assertEqual(html("[[second|x]]", place), '<p><a href="https://example.org/second.html">x</a></p>\n')

    def test_link_to_no_page(self):
        with self.assertRaises(FolioError) as caught:
            html("one\ntwo [[third]]\n")
        self.assertEqual(str(caught.exception), "pages/guide/first.md:2: there is no page 'third' to link to")

    def test_links_of_a_page(self):
        site = small_site("[[second]] and `[[code]]`\n\n- [[guide/first]]\n- [[second|again]]\n")
        found = links_of(site, site.find("guide/first"))
        self.assertEqual([page.name for page in found], ["second", "guide/first", "second"])


if __name__ == "__main__":
    unittest.main()
