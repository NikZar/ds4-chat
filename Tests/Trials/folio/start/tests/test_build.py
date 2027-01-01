import os
import unittest
from xml.etree import ElementTree

from folio.errors import FileError, FolioError
from folio.files import Output, files_under, read_text
from folio.urls import Elsewhere, Place, is_outside

from tests.helpers import build, files_in, folder, page, read, run

SITE = {
    "folio.conf": "title = Notes & more\naddress = https://example.org/notes\n",
    "pages/first.md": page("See [[deep/second]].\n", title="First", date="2024-03-01", tags="Slow food, tea"),
    "pages/deep/second.md": page("Back to [[first|the *first*]].\n", title="Second", date="2024-03-05", tags="tea"),
    "pages/third.md": page("No links.\n"),
    "static/style.css": "p {}\n",
}


class UrlTests(unittest.TestCase):
    def test_urls_from_a_file_of_the_site(self):
        self.assertEqual(Place("index.html").to("bread/rye.html"), "bread/rye.html")
        self.assertEqual(Place("tags/tea.html").to("bread/rye.html"), "../bread/rye.html")
        self.assertEqual(Place("bread/rye.html").to("bread/spelt.html"), "spelt.html")
        self.assertEqual(Place("index.html").to("a file.html"), "a%20file.html")

    def test_urls_from_outside(self):
        self.assertEqual(Elsewhere("https://example.org/x").to("a/b.html"), "https://example.org/x/a/b.html")

    def test_what_is_outside(self):
        for url in ("https://example.org", "mailto:me", "#top", "//example.org"):
            self.assertTrue(is_outside(url), url)
        self.assertFalse(is_outside("pictures/loaf.png"))


class FileTests(unittest.TestCase):
    def test_files_of_a_folder(self):
        root = folder(self, {"pages/b.md": "b", "pages/a/z.md": "z", "pages/.hidden.md": "h", "pages/.git/c.md": "c", "pages/note.txt": "n"})
        self.assertEqual(files_under(root, "pages", ".md"), ["pages/a/z.md", "pages/b.md"])
        self.assertEqual(files_under(root, "static"), [])

    def test_a_file_that_is_not_text(self):
        root = folder(self)
        with open(os.path.join(root, "a.md"), "wb") as f:
            f.write(b"\xff\xfe")
        with self.assertRaises(FileError) as caught:
            read_text(root, "a.md")
        self.assertEqual(str(caught.exception), "a.md: is not text")

    def test_output_is_written_at_the_end(self):
        out = folder(self)
        output = Output()
        output.add("a/b.html", "è", "one")
        output.add("c.bin", b"\x00", "two")
        self.assertEqual(files_in(out), [])
        self.assertEqual(output.write(out), 2)
        self.assertEqual(files_in(out), ["a/b.html", "c.bin"])
        self.assertEqual(read(out, "a/b.html"), "è")

    def test_a_file_is_written_once(self):
        output = Output()
        output.add("a.html", "1", "one")
        with self.assertRaises(FolioError) as caught:
            output.add("a.html", "2", "two")
        self.assertEqual(str(caught.exception), "a.html would be written twice: for one and for two")


class CommandTests(unittest.TestCase):
    def test_list(self):
        code, out, _ = run("list", folder(self, SITE))
        self.assertEqual((code, out), (0, "2024-03-05\tdeep/second\tSecond\n2024-03-01\tfirst\tFirst\n-\tthird\tThird\n"))

    def test_list_by_title(self):
        code, out, _ = run("list", folder(self, {**SITE, "folio.conf": "order = title\n"}))
        self.assertEqual([line.split("\t")[1] for line in out.splitlines()], ["first", "deep/second", "third"])

    def test_show(self):
        root = folder(self, SITE)
        code, out, _ = run("show", root, "first")
        self.assertEqual((code, out), (0, "file\tpages/first.md\ntitle\tFirst\ndate\t2024-03-01\n"
                                          "tags\tSlow food, tea\nauthors\t-\ntemplate\tpage\n"))
        self.assertEqual(run("show", root, "fourth"), (2, "", "folio: there is no page 'fourth'\n"))

    def test_tags(self):
        self.assertEqual(run("tags", folder(self, SITE))[1], "Slow food\t1\ntea\t2\n")

    def test_links(self):
        self.assertEqual(run("links", folder(self, SITE))[1], "deep/second\tfirst\nfirst\tdeep/second\n")

    def test_mistakes(self):
        root = folder(self, {"pages/a.md": page("One.\n\nSee [[b]].\n", title="A")})
        out = os.path.join(folder(self), "out")
        code, text, err = run("build", root, out)
        self.assertEqual((code, text, err), (2, "", "folio: pages/a.md:6: there is no page 'b' to link to\n"))
        self.assertFalse(os.path.exists(out))

    def test_not_a_site(self):
        code, _, err = run("list", folder(self))
        self.assertEqual(code, 3)
        self.assertTrue(err.startswith("folio: "))


class BuildTests(unittest.TestCase):
    def test_files(self):
        self.assertEqual(files_in(build(self, SITE)), [
            "deep/second.html", "feed.xml", "first.html", "index.html", "style.css",
            "tags/index.html", "tags/slow-food.html", "tags/tea.html", "third.html"])

    def test_a_page(self):
        text = read(build(self, SITE), "deep/second.html")
        self.assertIn("<title>Second - Notes &amp; more</title>", text)
        self.assertIn('<p>Back to <a href="../first.html">the <em>first</em></a>.</p>', text)
        self.assertIn('<a href="../tags/tea.html">tea</a>', text)

    def test_lists_of_pages(self):
        out = build(self, SITE)
        index = read(out, "index.html")
        self.assertLess(index.index('href="deep/second.html"'), index.index('href="first.html"'))
        self.assertIn('<a href="../first.html">First</a>', read(out, "tags/slow-food.html"))
        self.assertIn('<a href="tea.html">tea</a> (2)', read(out, "tags/index.html"))

    def test_feed(self):
        channel = ElementTree.fromstring(read(build(self, SITE), "feed.xml")).find("channel")
        self.assertEqual(channel.findtext("title"), "Notes & more")
        self.assertEqual([item.findtext("title") for item in channel.findall("item")], ["Second", "First"])
        item = channel.findall("item")[1]
        self.assertEqual(item.findtext("link"), "https://example.org/notes/first.html")
        self.assertEqual([c.text for c in item.findall("category")], ["Slow food", "tea"])
        self.assertIn('<a href="https://example.org/notes/deep/second.html">Second</a>', item.findtext("description"))

    def test_no_feed_without_an_address(self):
        self.assertNotIn("feed.xml", files_in(build(self, {"pages/a.md": "text"})))

    def test_templates_of_the_site(self):
        out = build(self, {
            "pages/a.md": page("text", template="bare"),
            "templates/bare.html": "{{ page.name }}|{{ page.body | raw }}",
            "templates/foot.html": "the end",
        })
        self.assertEqual(read(out, "a.html"), "a|<p>text</p>\n")
        self.assertTrue(read(out, "index.html").endswith("the end"))

    def test_two_things_in_one_file(self):
        code, _, err = run("build", folder(self, {"pages/index.md": "text"}), folder(self))
        self.assertEqual((code, err), (2, "folio: index.html would be written twice: for pages/index.md and for the index\n"))

    def test_other_files_are_left_alone(self):
        out = folder(self, {"mine.txt": "mine"})
        self.assertEqual(run("build", folder(self, SITE), out)[0], 0)
        self.assertEqual(read(out, "mine.txt"), "mine")


if __name__ == "__main__":
    unittest.main()
