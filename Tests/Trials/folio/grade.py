"""The grader of the exercise.

    python3 grade.py REPO STAGE

Prints a JSON object: the name of each check, and "pass" or what went wrong. A stage is graded
with the checks of the stages before it too. The checks named "kept: ..." are true from the
start and must stay true; the others are false until their stage is done.

It only reads REPO: each check runs the program on small sites it writes in a temporary folder.
Most of the sites bring their own templates, that write plain marks, so that no check depends on
how the built-in ones are written. Urls are followed from the file they are in, and not compared
as they are written.
"""

import html.parser
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import urljoin
from xml.etree import ElementTree

REPO = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else "."
WORK = tempfile.mkdtemp(prefix="folio-grade-")
ADDRESS = "https://example.org/site"
CHECKS = []
made = 0


def check(stage, name):
    def register(f):
        CHECKS.append((stage, name, f))
        return f
    return register


# Sites

def site(files):
    """The name of a new folder, inside WORK, with these files."""
    global made
    made += 1
    name = f"site{made}"
    for path, text in files.items():
        target = os.path.join(WORK, name, *path.split("/"))
        os.makedirs(os.path.dirname(target), exist_ok=True)
        with open(target, "w", encoding="utf-8") as f:
            f.write(text)
    return name


def page(text="", **fields):
    return "---\n" + "".join(f"{name}: {value}\n" for name, value in fields.items()) + "---\n" + text


def folio(*arguments):
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1", PYTHONPATH=REPO)
    p = subprocess.run([sys.executable, "-m", "folio", *arguments], cwd=WORK, env=env, capture_output=True, encoding="utf-8", timeout=30)
    return p.returncode, p.stdout, p.stderr


def told(command, files, *arguments):
    """What a command that must end well prints for a site."""
    code, out, err = folio(command, site(files), *arguments)
    assert code == 0, f"{command} ended with {code}: {err.strip()[-300:]}"
    return out


def build(files, *options):
    """The files of the result, a dict from path to text. The build must end well."""
    source = site(files)
    code, out, err = folio("build", source, source + "-out", *options)
    assert code == 0, f"build ended with {code}: {err.strip()[-300:]}"
    found = {}
    top = os.path.join(WORK, source + "-out")
    for path, _, names in os.walk(top):
        for name in names:
            full = os.path.join(path, name)
            with open(full, encoding="utf-8") as f:
                found[os.path.relpath(full, top).replace(os.sep, "/")] = f.read()
    return found


def mistake(files, where="", word="", options=()):
    """The build must refuse in the usual way: exit code 2, one line, and nothing written."""
    source = site(files)
    code, out, err = folio("build", source, source + "-out", *options)
    assert code == 2, f"exit {code}, wanted 2: {(err or out).strip()[-200:]}"
    assert err.startswith("folio: " + where) and err.count("\n") == 1, f"told as {err.strip()[-200:]!r}, wanted one line starting with {'folio: ' + where!r}"
    assert word in err.split(": ", 2)[-1].lower(), f"the message {err.strip()!r} does not say {word!r}"
    assert not os.path.exists(os.path.join(WORK, source + "-out")), "something was written in spite of the mistake"


# Looking at the result

def same(found, wanted):
    assert found == wanted, f"got {found!r}, wanted {wanted!r}"


def has(found, path):
    assert path in found, f"there is no {path}; the files are {sorted(found)}"
    return found[path]


def hasnt(found, path):
    assert path not in found, f"{path} should not have been written"


def follow(file, url):
    """The file of the result, with the heading if there is one, where a relative url leads from a file."""
    assert "://" not in url, f"{file} has the url {url!r}, wanted a relative one"
    # The result is inside some folders, so that a url that climbs out of it is seen.
    top = "http://x/some/folder/out/"
    target = urljoin(top + file, url)
    assert target.startswith(top), f"{file} has the url {url!r}, which leads out of the site"
    return target[len(top):]


class _Reader(html.parser.HTMLParser):
    def __init__(self, text):
        super().__init__()
        self.links, self.headings, self.refresh, self.open = [], [], [], []
        self.feed(text)
        self.close()

    def handle_starttag(self, tag, attributes):
        attributes = dict(attributes)
        if tag == "a":
            self.links.append([attributes.get("href") or "", ""])
            self.open.append(("a", self.links[-1]))
        elif tag in ("h1", "h2", "h3", "h4"):
            self.headings.append([attributes.get("id"), ""])
            self.open.append((tag, self.headings[-1]))
        elif tag == "meta" and (attributes.get("http-equiv") or "").lower() == "refresh":
            self.refresh.append(attributes.get("content") or "")

    def handle_endtag(self, tag):
        self.open = [one for one in self.open if one[0] != tag]

    def handle_data(self, data):
        for _, one in self.open:
            one[1] += data


def links(file, text):
    """The links of a piece of HTML that is in this file: pairs of where each leads and its text."""
    return [(follow(file, url), shown.strip()) for url, shown in _Reader(text).links]


def leads(found, file):
    """Where the links of a file of the result lead."""
    return [target for target, _ in links(file, has(found, file))]


def headings(text):
    return [(name, shown.strip()) for name, shown in _Reader(text).headings]


def feed(found):
    """The items of the feed, each a dict."""
    items = []
    for item in ElementTree.fromstring(has(found, "feed.xml")).iter("item"):
        items.append({"title": item.findtext("title"), "link": item.findtext("link"), "text": (item.findtext("description") or "").strip(),
                      "tags": [c.text for c in item.findall("category")]})
    return items


def names(listing):
    """The names of the pages that `folio list` gives."""
    return [line.split("\t")[1] for line in listing.splitlines()]


# Templates that write marks
PAGE = '{{ page.title }}|{{ page.authors | join "+" }}|{% for t in page.tags %}{{ t.name }}+{% endfor %}|{{ page.body | raw }}'
LIST = "{% for p in pages %}{{ p.name }} {% endfor %}"
TURN = LIST + "|{{ newer }}|{{ older }}"
SHORT = "{% for p in pages %}{{ p.name }}=[{{ p.summary | raw }}]{% endfor %}"
BACK = "{% for p in page.linked_from %}{{ p.name }}={{ p.url }} {% endfor %}"
CONF = f"title = Site\naddress = {ADDRESS}\n"

PLAIN = {
    "folio.conf": CONF,
    "pages/first.md": page("See [[deep/second]] & <b>.\n", title="First", date="2024-03-01", tags="tea"),
    "pages/deep/second.md": page("Back to [[first|the *first*]].\n\n![a](pics/a.png)\n", title="Second", date="2024-03-05", tags="tea, Rye bread"),
    "pages/third.md": page("Nothing.\n"),
    "static/style.css": "p {}\n",
}


# Kept from the start

@check(0, "kept: the tests of the project pass")
def _():
    env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
    # In a copy: a test of the project may write beside itself, and REPO is only to be read.
    copy = os.path.join(WORK, "project")
    shutil.copytree(REPO, copy, ignore=shutil.ignore_patterns(".git", "__pycache__"))
    p = subprocess.run([sys.executable, "-m", "unittest", "discover", "-s", "tests"], cwd=copy, env=env, capture_output=True, text=True, timeout=120)
    assert p.returncode == 0, re.sub(r" in [0-9.]+s", "", p.stderr.strip())[-300:]


@check(0, "kept: list, show, tags and links")
def _():
    same(told("list", PLAIN), "2024-03-05\tdeep/second\tSecond\n2024-03-01\tfirst\tFirst\n-\tthird\tThird\n")
    same(names(told("list", {**PLAIN, "folio.conf": "order = title\n"})), ["first", "deep/second", "third"])
    same(told("tags", PLAIN), "Rye bread\t1\ntea\t2\n")
    same(told("links", PLAIN), "deep/second\tfirst\nfirst\tdeep/second\n")
    assert "title\tSecond\n" in told("show", PLAIN, "deep/second"), "show does not give the title"


@check(0, "kept: the files of a site and its relative links")
def _():
    found = build(PLAIN)
    same(sorted(found), ["deep/second.html", "feed.xml", "first.html", "index.html", "style.css", "tags/index.html", "tags/rye-bread.html", "tags/tea.html", "third.html"])
    assert '<a href="../first.html">the <em>first</em></a>' in found["deep/second.html"], "the link of deep/second.html to first.html has changed"
    assert 'src="../pics/a.png"' in found["deep/second.html"], "the image of deep/second.html has changed"
    assert "&amp; &lt;b&gt;" in found["first.html"], "the text of first.html is not escaped"
    for file in ("index.html", "tags/tea.html"):
        for target in ("deep/second.html", "first.html"):
            assert target in leads(found, file), f"{file} does not lead to {target}"


@check(0, "kept: a mistake is one line, and nothing is written")
def _():
    mistake({"pages/a.md": page("One.\n\nSee [[b]].\n", title="A")}, "pages/a.md:6: ")
    mistake({"pages/a.md": page("One.\n", colour="red")}, "pages/a.md:2: ")
    mistake({"folio.conf": "title = A\ncolour = red\n", "pages/a.md": "One.\n"}, "folio.conf:2: ")
    same(folio("list", "nowhere")[0], 3)


@check(0, "kept: two things in the same file are a mistake")
def _():
    mistake({"pages/index.md": "One.\n"})
    mistake({"pages/tags/tea.md": "One.\n", "pages/b.md": page(tags="tea")})


@check(0, "kept: the feed")
def _():
    items = feed(build(PLAIN))
    same([item["title"] for item in items], ["Second", "First"])
    same(items[1]["link"], ADDRESS + "/first.html")
    same(items[1]["text"], f'<p>See <a href="{ADDRESS}/deep/second.html">Second</a> &amp; &lt;b&gt;.</p>')
    same(len(feed(build({**PLAIN, "folio.conf": CONF + "feed_items = 1\n"}))), 1)
    hasnt(build({"pages/a.md": page(date="2024-03-01")}), "feed.xml")


@check(0, "kept: the defaults, for a page alone")
def _():
    files = {"folio.conf": "[defaults]\nauthors = Ann, Bo\ntemplate = one\n", "templates/one.html": "one " + PAGE, "templates/two.html": "two " + PAGE}
    same(has(build({**files, "pages/a.md": page(authors="Cy")}), "a.html"), "one A|Ann+Bo+Cy||")
    same(has(build({**files, "pages/a.md": page(template="two")}), "a.html"), "two A|Ann+Bo||")


@check(0, "kept: templates of the site")
def _():
    found = build({"pages/a.md": page(title="<A>"), "templates/index.html": "{% for p in pages %}{{ p.title }}{% if p.date %}yes{% else %}no{% endif %}{% endfor %}"})
    same(has(found, "index.html"), "&lt;A&gt;no")
    mistake({"pages/a.md": "One.\n", "templates/index.html": "a\n{{ pages.nothing }}"}, "templates/index.html:2: ")


# Stage 1: the fields of each page are its own, and tags with the same slug are one

SHARED = {
    "folio.conf": CONF + "[defaults]\ntags = all\nauthors = Ann\n",
    "pages/a.md": page(title="A", date="2024-03-03", tags="red", authors="Bo"),
    "pages/b.md": page(title="B", date="2024-03-02", tags="blue"),
    "pages/c.md": page(title="C", date="2024-03-01", authors="Cy"),
    "templates/page.html": PAGE,
    "templates/tag.html": LIST,
}

SPELLED = {
    "folio.conf": CONF + "order = title\n",
    "pages/a.md": page(title="Zed", date="2024-03-03", tags="slow food, Tea"),
    "pages/b.md": page(title="Alpha", date="2024-03-01", tags="Slow Food"),
    "pages/c.md": page(title="Mid", date="2024-03-02", tags="tea, SLOW-FOOD"),
    "templates/page.html": PAGE,
    "templates/tag.html": "{{ tag.name }}: " + LIST,
    "templates/tags.html": "{% for t in tags %}{{ t.name }}={{ t.count }};{% endfor %}",
}


@check(1, "each tag is counted on its own pages")
def _():
    same(told("tags", SHARED), "all\t3\nblue\t1\nred\t1\n")


@check(1, "each page is signed by its own authors")
def _():
    found = build(SHARED)
    same([has(found, f"{name}.html").split("|")[1] for name in "abc"], ["Ann+Bo", "Ann", "Ann+Cy"])


@check(1, "the tags on each page, in the lists and in the feed are its own")
def _():
    found = build(SHARED)
    same([has(found, f"{name}.html").split("|")[2] for name in "abc"], ["all+red+", "all+blue+", "all+"])
    same([has(found, f"tags/{name}.html").split() for name in ("all", "blue", "red")], [["a", "b", "c"], ["b"], ["a"]])
    same([item["tags"] for item in feed(found)], [["all", "red"], ["all", "blue"], ["all"]])


@check(1, "show gives the defaults and the fields of the page")
def _():
    lines = told("show", SHARED, "b").splitlines()
    assert "tags\tall, blue" in lines and "authors\tAnn" in lines, f"got {lines!r}"


@check(1, "two tags with the same slug are one line of tags")
def _():
    same(told("tags", {"pages/a.md": page(tags="Crème brûlée"), "pages/b.md": page(tags="creme brulee, eggs")}), "Crème brûlée\t2\neggs\t1\n")


@check(1, "two tags with the same slug have one file, with the pages of both")
def _():
    found = build(SPELLED)
    same(sorted(path for path in found if path.startswith("tags/")), ["tags/index.html", "tags/slow-food.html", "tags/tea.html"])
    same(has(found, "tags/slow-food.html").split(": ")[1].split(), ["b", "c", "a"])


@check(1, "a tag is written as the first page in the order of the site writes it")
def _():
    same(told("tags", SPELLED), "Slow Food\t3\ntea\t2\n")
    newest = {**SPELLED, "folio.conf": CONF}
    same(told("tags", newest), "slow food\t3\nTea\t2\n")


@check(1, "a tag is written in the same way everywhere")
def _():
    found = build(SPELLED)
    same([has(found, f"{name}.html").split("|")[2] for name in "abc"], ["Slow Food+tea+", "Slow Food+", "tea+Slow Food+"])
    same(has(found, "tags/slow-food.html").split(": ")[0], "Slow Food")
    same(has(found, "tags/index.html"), "Slow Food=3;tea=2;")
    same({item["title"]: item["tags"] for item in feed(found)}, {"Zed": ["Slow Food", "tea"], "Alpha": ["Slow Food"], "Mid": ["tea", "Slow Food"]})
    assert "tags\tSlow Food, tea" in told("show", SPELLED, "a").splitlines(), "show writes the tags in another way"


@check(1, "a page that gives a tag twice has it once")
def _():
    files = {"folio.conf": "[defaults]\ntags = Tea\n", "pages/a.md": page(tags="red, tea, Red"), "pages/b.md": page(), "templates/page.html": PAGE, "templates/tag.html": LIST}
    same(told("tags", files), "red\t1\nTea\t2\n")
    found = build(files)
    same(has(found, "a.html").split("|")[2], "Tea+red+")
    same(has(found, "tags/red.html").split(), ["a"])


# Stage 2: drafts and aliases

DRAFTS = {
    "folio.conf": CONF,
    "pages/a.md": page("One.\n", title="A", date="2024-03-01", tags="tea"),
    "pages/b.md": page("To [[a]] and [[c]].\n", title="B", date="2024-03-02", tags="tea, plans", draft="yes"),
    "pages/c.md": page("To [[a]].\n", title="C", date="2024-03-03", tags="tea", draft="no"),
    "templates/index.html": LIST,
    "templates/tag.html": LIST,
}

MOVED = {
    "folio.conf": CONF,
    "pages/soup.md": page("Hot.\n", title="Soup & more", date="2024-03-02", tags="tea", aliases="old/soups/onion, broth"),
    "pages/deep/b.md": page("Try [[old/soups/onion]] or [[broth|this]].\n", title="B", date="2024-03-01"),
    "templates/index.html": LIST,
    "templates/tag.html": LIST,
}


@check(2, "a draft is not built, and is in no list")
def _():
    found = build(DRAFTS)
    hasnt(found, "b.html")
    same(has(found, "index.html").split(), ["c", "a"])
    same(has(found, "tags/tea.html").split(), ["c", "a"])
    same([item["title"] for item in feed(found)], ["C", "A"])


@check(2, "list, tags, links and show leave drafts out")
def _():
    same(names(told("list", DRAFTS)), ["c", "a"])
    same(told("tags", DRAFTS), "tea\t2\n")
    same(told("links", DRAFTS), "c\ta\n")
    same(folio("show", site(DRAFTS), "b")[0], 2)


@check(2, "a tag that only drafts have is not there")
def _():
    found = build(DRAFTS)
    hasnt(found, "tags/plans.html")
    assert "plans" not in has(found, "tags/index.html"), "tags/index.html has the tag of a draft"


@check(2, "with --drafts the build has them like the others")
def _():
    found = build(DRAFTS, "--drafts")
    has(found, "b.html")
    same(has(found, "index.html").split(), ["c", "b", "a"])
    same(has(found, "tags/plans.html").split(), ["b"])
    same([item["title"] for item in feed(found)], ["C", "B", "A"])


@check(2, "--drafts with the other commands")
def _():
    same(names(told("list", DRAFTS, "--drafts")), ["c", "b", "a"])
    same(told("tags", DRAFTS, "--drafts"), "plans\t1\ntea\t3\n")
    same(told("links", DRAFTS, "--drafts"), "c\ta\nb\ta\nb\tc\n")
    assert "title\tB" in told("show", DRAFTS, "b", "--drafts"), "show --drafts does not give the draft"


@check(2, "a link to a draft is a mistake that says so")
def _():
    files = {"pages/a.md": page("One.\n\nSee [[plan]].\n", title="A"), "pages/plan.md": page("Soon.\n", draft="yes")}
    mistake(files, "pages/a.md:6: ", "draft")
    assert ("plan.html", "Plan") in links("a.html", has(build(files, "--drafts"), "a.html")), "with --drafts the link does not work"


@check(2, "the links inside a draft are not looked at without --drafts")
def _():
    files = {"pages/a.md": "One.\n", "pages/b.md": page("See [[nothing]].\n", draft="yes")}
    hasnt(build(files), "b.html")
    mistake(files, "pages/b.md:4: ", options=["--drafts"])


@check(2, "draft among the defaults")
def _():
    files = {"folio.conf": "[defaults]\ndraft = yes\n", "pages/a.md": page(draft="no"), "pages/b.md": page(title="B")}
    same(names(told("list", files)), ["a"])
    same(names(told("list", files, "--drafts")), ["a", "b"])


@check(2, "a draft does not say how a tag is written")
def _():
    files = {"pages/a.md": page(date="2024-03-02", tags="Green Tea", draft="yes"), "pages/b.md": page(date="2024-03-01", tags="green tea")}
    same(told("tags", files), "green tea\t1\n")
    same(told("tags", files, "--drafts"), "Green Tea\t2\n")


@check(2, "the file of an alias sends the reader to the page")
def _():
    found = build(MOVED)
    for file in ("old/soups/onion.html", "broth.html"):
        text = has(found, file)
        refresh = _Reader(text).refresh
        assert len(refresh) == 1 and refresh[0].startswith("0; url="), f"{file} has the refresh {refresh!r}, wanted one like '0; url=URL'"
        same(follow(file, refresh[0][len("0; url="):]), "soup.html")
        assert "soup.html" in leads(found, file), f"{file} has no link to soup.html"


@check(2, "a link by an alias goes straight to the page")
def _():
    same(links("deep/b.html", has(build({**MOVED, "templates/page.html": "{{ page.body | raw }}"}), "deep/b.html")), [("soup.html", "Soup & more"), ("soup.html", "this")])
    same(told("links", MOVED), "deep/b\tsoup\ndeep/b\tsoup\n")


@check(2, "old names are in no list")
def _():
    found = build(MOVED)
    has(found, "broth.html")
    same(has(found, "index.html").split(), ["soup", "deep/b"])
    same(has(found, "tags/tea.html").split(), ["soup"])
    same([item["link"] for item in feed(found)], [ADDRESS + "/soup.html", ADDRESS + "/deep/b.html"])
    same(names(told("list", MOVED)), ["soup", "deep/b"])


@check(2, "an alias that is the name of a page is a mistake")
def _():
    has(build({"pages/a.md": page(aliases="c"), "pages/b.md": "One.\n"}), "c.html")
    mistake({"pages/a.md": page(aliases="b"), "pages/b.md": "One.\n"})


@check(2, "the same alias for two pages is a mistake")
def _():
    has(build({"pages/a.md": page(aliases="c"), "pages/b.md": page(aliases="d")}), "d.html")
    mistake({"pages/a.md": page(aliases="c"), "pages/b.md": page(aliases="d, c")})


@check(2, "the aliases of a draft are left out with it")
def _():
    files = {"pages/a.md": page(aliases="old", draft="yes"), "pages/b.md": "One.\n"}
    hasnt(build(files), "old.html")
    has(build(files, "--drafts"), "old.html")
    mistake({**files, "pages/b.md": "See [[old]].\n"}, "pages/b.md:1: ")


@check(2, "the README names drafts and aliases")
def _():
    text = open(os.path.join(REPO, "README.md"), encoding="utf-8").read()
    for word in ("--drafts", "draft", "aliases"):
        assert word in text, f"README.md does not mention {word!r}"


# Stage 3: per_page and summaries

def many(count, conf="", **more):
    """A site with the pages p1, p2, ... from the newest, all with the tag 'Hot soup'."""
    files = {f"pages/p{i}.md": page(f"Text {i}.\n", date=f"2024-03-{30 - i}", tags="Hot soup") for i in range(1, count + 1)}
    return {"folio.conf": CONF + conf, "templates/index.html": TURN, "templates/tag.html": TURN, **files, **more}


def turns(found, first):
    """The files of a list, from the first one on, as (file, pages, file before, file after)."""
    result, file, seen = [], first, set()
    while file and file not in seen:
        seen.add(file)
        pages, newer, older = has(found, file).split("|")
        newer, older = (follow(file, url) if url else "" for url in (newer.strip(), older.strip()))
        result.append((file, pages.split(), newer, older))
        file = older
    return result


@check(3, "the index goes on in more files")
def _():
    same(turns(build(many(5, "per_page = 2\n")), "index.html"), [
        ("index.html", ["p1", "p2"], "", "index-2.html"),
        ("index-2.html", ["p3", "p4"], "index.html", "index-3.html"),
        ("index-3.html", ["p5"], "index-2.html", "")])


@check(3, "the page of a tag goes on in more files")
def _():
    same(turns(build(many(5, "per_page = 3\n")), "tags/hot-soup.html"), [
        ("tags/hot-soup.html", ["p1", "p2", "p3"], "", "tags/hot-soup-2.html"),
        ("tags/hot-soup-2.html", ["p4", "p5"], "tags/hot-soup.html", "")])


@check(3, "no file more than needed")
def _():
    found = build(many(4, "per_page = 2\n"))
    same(len(turns(found, "index.html")), 2)
    hasnt(found, "index-3.html")
    hasnt(build(many(2, "per_page = 2\n")), "index-2.html")


@check(3, "without per_page each list is one file")
def _():
    found = build(many(12))
    everything = [f"p{i}" for i in range(1, 13)]
    same(turns(found, "index.html"), [("index.html", everything, "", "")])
    same(turns(found, "tags/hot-soup.html"), [("tags/hot-soup.html", everything, "", "")])
    hasnt(found, "index-2.html")


@check(3, "the built-in templates link the files of a list")
def _():
    files = {name: text for name, text in many(3, "per_page = 1\n").items() if not name.startswith("templates/")}
    found = build(files)
    for before, file, after in (("index.html", "index-2.html", "index-3.html"), ("tags/hot-soup.html", "tags/hot-soup-2.html", "tags/hot-soup-3.html")):
        targets = leads(found, file)
        assert before in targets and after in targets, f"{file} leads to {targets}, wanted also {before} and {after}"
        assert "p2.html" in targets and "p1.html" not in targets, f"{file} leads to {targets}, wanted only the second page of the site"


@check(3, "per_page is a whole number, 1 or more")
def _():
    has(build(many(2, "per_page = 1\n")), "index-2.html")
    for value in ("0", "two", "-1"):
        mistake({"folio.conf": f"title = A\nper_page = {value}\n", "pages/a.md": "One.\n"}, "folio.conf:2: ")


@check(3, "the count of a tag is that of all its pages")
def _():
    found = build(many(5, "per_page = 2\n", **{"templates/tag.html": "{{ tag.count }}", "templates/tags.html": "{% for t in tags %}{{ t.count }}{% endfor %}"}))
    same([has(found, f"tags/{name}.html") for name in ("index", "hot-soup", "hot-soup-2", "hot-soup-3")], ["5"] * 4)


@check(3, "drafts take no place in the files of a list")
def _():
    files = many(4, "per_page = 2\n", **{"pages/p2.md": page(date="2024-03-28", tags="hot soup", draft="yes")})
    same([pages for _, pages, _, _ in turns(build(files), "index.html")], [["p1", "p3"], ["p4"]])
    same([pages for _, pages, _, _ in turns(build(files, "--drafts"), "tags/hot-soup.html")], [["p1", "p2"], ["p3", "p4"]])


@check(3, "a site with nothing to show still has its index")
def _():
    same(turns(build(many(0, "per_page = 2\n", **{"pages/a.md": page(draft="yes")})), "index.html"), [("index.html", [], "", "")])


@check(3, "a page or a tag in the place of a further file is a mistake")
def _():
    files = many(3, "per_page = 2\n")
    has(build(files), "index-2.html")
    mistake({**files, "pages/index-2.md": "One.\n"})
    mistake({**files, "pages/p3.md": page(tags="hot soup, hot soup 2")})


SUMMED = {
    "folio.conf": CONF,
    "pages/deep/a.md": page("Short, see [[b]].\n\n![x](pics/x.png)\n\n<!-- more -->\n\nLong, see [[deep/c]].\n", title="A", date="2024-03-03", tags="tea"),
    "pages/b.md": page("All of *b*.\n", title="B", date="2024-03-02", tags="tea"),
    "pages/deep/c.md": page("Start.\n<!-- more -->\nEnd.\n", title="C", date="2024-03-01"),
    "templates/index.html": SHORT,
    "templates/tag.html": SHORT,
    "templates/page.html": "{{ page.body | raw }}",
}


def summaries(text):
    """What SHORT wrote, as a dict from the name of each page to its summary."""
    return {name: inside.strip() for name, inside in (part.split("=[", 1) for part in text.split("]") if "=[" in part)}


@check(3, "the summary is what comes before the line")
def _():
    found = summaries(has(build(SUMMED), "index.html"))
    same(found["deep/c"], "<p>Start.</p>")
    same(found["b"], "")
    assert "Short" in found["deep/a"] and "Long" not in found["deep/a"], f"the summary of deep/a is {found['deep/a']!r}"


@check(3, "the line writes nothing in the page")
def _():
    files = {**SUMMED, "pages/deep/c.md": page("Start.\n\n<!-- more -->\n\nEnd.\n", title="C")}
    same(has(build(files), "deep/c.html").split(), ["<p>Start.</p>", "<p>End.</p>"])


@check(3, "in a piece of code the line is code")
def _():
    files = {**SUMMED, "pages/b.md": page("One.\n\n```\n<!-- more -->\n```\n\nTwo.\n\n<!-- more -->\n\nThree.\n")}
    found = build(files)
    same(has(found, "b.html").count("&lt;!-- more --&gt;"), 1)
    short = summaries(has(found, "index.html"))["b"]
    assert "Two." in short and "Three." not in short, f"the summary is {short!r}"


@check(3, "the links of a summary are right in every list")
def _():
    found = build(SUMMED)
    for file in ("index.html", "tags/tea.html"):
        short = summaries(has(found, file))["deep/a"]
        same(links(file, short), [("b.html", "B")])
        same(follow(file, short.split('src="')[1].split('"')[0]), "pics/x.png")
    assert ("deep/c.html", "C") in links("deep/a.html", has(found, "deep/a.html")), "the link in deep/a.html is not right any more"


@check(3, "the feed gives the summary when there is one")
def _():
    found = {item["title"]: item["text"] for item in feed(build(SUMMED))}
    same(found["C"], "<p>Start.</p>")
    same(found["B"], "<p>All of <em>b</em>.</p>")
    assert f'href="{ADDRESS}/b.html"' in found["A"] and "Long" not in found["A"], f"the text of A in the feed is {found['A']!r}"


@check(3, "the built-in lists show the summaries")
def _():
    found = build({name: text for name, text in SUMMED.items() if not name.startswith("templates/")})
    for file in ("index.html", "tags/tea.html"):
        text = has(found, file)
        assert "<p>Short, see <a " in text, f"{file} does not show the summary of A as HTML"
        assert "Long" not in text, f"{file} shows more than the summary"


@check(3, "a link by an alias in a summary, and links counted once")
def _():
    files = {**SUMMED, "pages/b.md": page("All.\n", title="B", date="2024-03-02", aliases="old/b"),
             "pages/deep/a.md": page("See [[old/b]].\n\n<!-- more -->\n\nLong.\n", title="A", date="2024-03-03", tags="tea")}
    same(links("tags/tea.html", summaries(has(build(files), "tags/tea.html"))["deep/a"]), [("b.html", "B")])
    same(told("links", files), "deep/a\tb\n")


@check(3, "the README names per_page and the summaries")
def _():
    text = open(os.path.join(REPO, "README.md"), encoding="utf-8").read()
    for word in ("per_page", "summary", "<!-- more -->"):
        assert word in text, f"README.md does not mention {word!r}"


# Stage 4: links to headings, and linked_from

HEADED = {
    "folio.conf": CONF,
    "pages/deep/a.md": page("# Salt & *water*\n\nSee [[#second-day]], [[b#the-end]] and [[b#the-end|this]].\n\n## Second day\n\nText.\n",
                            title="A", date="2024-03-02", aliases="old/a", tags="tea"),
    "pages/b.md": page("See [[deep/a#salt-water]] and [[old/a#second-day]].\n\n## The `end`\n\nText.\n", title="B", date="2024-03-01"),
    "templates/page.html": "{{ page.body | raw }}",
}


@check(4, "a heading has the slug of its text for id")
def _():
    text = has(build({"pages/a.md": "# One\n\n## First *day*, `again` & more\n\n> ### Crème\n\n```\n# not one\n```\n", "templates/page.html": "{{ page.body | raw }}"}), "a.html")
    same(headings(text), [("one", "One"), ("first-day-again-more", "First day, again & more"), ("creme", "Crème")])
    assert "First <em>day</em>, <code>again</code> &amp; more</h2>" in text, f"the inside of the heading has changed: {text!r}"


@check(4, "headings with the same slug are numbered")
def _():
    files = {"pages/a.md": "# Day\n\n## day\n\n# Night\n\n### *Day*!\n\n[[#day-2|x]] [[#day-3]]\n", "pages/b.md": "# Day\n", "templates/page.html": "{{ page.body | raw }}"}
    found = build(files)
    same([name for name, _ in headings(has(found, "a.html"))], ["day", "day-2", "night", "day-3"])
    same([name for name, _ in headings(has(found, "b.html"))], ["day"])
    same(links("a.html", found["a.html"]), [("a.html#day-2", "x"), ("a.html#day-3", "Day!")])


@check(4, "the numbers go on after the end of the summary")
def _():
    files = {"pages/a.md": "## Day\n\n<!-- more -->\n\n## Day\n\nSee [[#day-2|x]].\n", "templates/page.html": "{{ page.body | raw }}", "templates/index.html": SHORT}
    found = build(files)
    same([name for name, _ in headings(has(found, "a.html"))], ["day", "day-2"])
    same(headings(summaries(has(found, "index.html"))["a"]), [("day", "Day")])


@check(4, "links to the headings of other pages, and of the page itself")
def _():
    found = build(HEADED)
    same([target for target, _ in links("deep/a.html", has(found, "deep/a.html"))], ["deep/a.html#second-day", "b.html#the-end", "b.html#the-end"])
    same([target for target, _ in links("b.html", has(found, "b.html"))][0], "deep/a.html#salt-water")


@check(4, "a link to a heading shows its text")
def _():
    found = build(HEADED)
    same([shown for _, shown in links("deep/a.html", has(found, "deep/a.html"))], ["Second day", "The end", "this"])
    assert ">Salt &amp; water</a>" in has(found, "b.html"), f"the link to the heading 'Salt & *water*' is not written as it should: {found['b.html']!r}"


@check(4, "a link to a heading by an alias")
def _():
    same(links("b.html", has(build(HEADED), "b.html"))[1], ("deep/a.html#second-day", "Second day"))


@check(4, "a link to a heading from a summary, in the lists and in the feed")
def _():
    files = {"folio.conf": CONF, "templates/index.html": SHORT, "templates/tag.html": SHORT,
             "pages/deep/a.md": page("See [[#end]] and [[b#top]].\n\n<!-- more -->\n\n## End\n", title="A", date="2024-03-02", tags="tea"), "pages/b.md": "# Top\n"}
    found = build(files)
    for file in ("index.html", "tags/tea.html"):
        same(links(file, summaries(has(found, file))["deep/a"]), [("deep/a.html#end", "End"), ("b.html#top", "Top")])
    same([url for url, _ in _Reader(feed(found)[0]["text"]).links], [ADDRESS + "/deep/a.html#end", ADDRESS + "/b.html#top"])


@check(4, "a link to a heading that is not there is a mistake")
def _():
    files = {"pages/a.md": page("One.\n\nSee [[b#end]].\n", title="A"), "pages/b.md": "## End\n"}
    has(build(files), "a.html")
    mistake({**files, "pages/b.md": "## Start\n"}, "pages/a.md:6: ")
    mistake({"pages/a.md": "## Start\n\nSee [[#end]].\n"}, "pages/a.md:3: ")
    mistake({**files, "pages/b.md": "```\n## End\n```\n"}, "pages/a.md:6: ")


@check(4, "a link to a heading of a draft")
def _():
    files = {"pages/a.md": "See [[b#end]].\n", "pages/b.md": page("## End\n", draft="yes")}
    same(links("a.html", has(build({**files, "templates/page.html": "{{ page.body | raw }}"}, "--drafts"), "a.html")), [("b.html#end", "End")])
    mistake(files, "pages/a.md:1: ", "draft")


@check(4, "folio links gives the page of a heading")
def _():
    lines = told("links", HEADED).splitlines()
    same([line for line in lines if line.startswith("b\t")], ["b\tdeep/a", "b\tdeep/a"])
    same([line for line in lines if line.endswith("\tb")], ["deep/a\tb", "deep/a\tb"])


BACKED = {
    "folio.conf": CONF + "order = title\n",
    "pages/deep/a.md": page("Myself: [[deep/a]] and [[#end]].\n\n## End\n", title="M", aliases="old"),
    "pages/b.md": page("[[deep/a]] and [[deep/a|again]], `[[c]]`.\n", title="Z"),
    "pages/c.md": page("[[old]]\n", title="Y"),
    "pages/d.md": page("[[deep/a#end]]\n", title="X"),
    "pages/e.md": page("[[old#end]] and [[b]]\n", title="A", draft="yes"),
    "templates/page.html": BACK,
}


def back(found, file):
    """What BACK wrote: the names of the pages, after looking at where their urls lead."""
    pairs = [part.split("=", 1) for part in has(found, file).split()]
    for name, url in pairs:
        same(follow(file, url), name + ".html")
    return [name for name, _ in pairs]


@check(4, "linked_from has each page once, in the order of the site")
def _():
    files = {**BACKED, "pages/c.md": page("[[deep/a]]\n", title="Y"), "pages/d.md": page("[[b]] and [[deep/a]]\n", title="X")}
    found = build(files)
    same(back(found, "deep/a.html"), ["d", "c", "b"])
    same(back(found, "b.html"), ["d"])
    same(back(found, "c.html"), [])


@check(4, "linked_from counts aliases and headings")
def _():
    same(back(build(BACKED), "deep/a.html"), ["d", "c", "b"])


@check(4, "linked_from and the drafts")
def _():
    same(back(build(BACKED), "b.html"), [])
    found = build(BACKED, "--drafts")
    same(back(found, "deep/a.html"), ["e", "d", "c", "b"])
    same(back(found, "b.html"), ["e"])


@check(4, "linked_from in the template of a list")
def _():
    found = build({"pages/deep/a.md": page(tags="tea"), "pages/b.md": "[[deep/a]]\n", "templates/tag.html": "{% for page in pages %}" + BACK + "{% endfor %}"})
    same(back(found, "tags/tea.html"), ["b"])


@check(4, "the built-in page shows who links to it")
def _():
    found = build({name: text for name, text in BACKED.items() if not name.startswith("templates/")})
    text = has(found, "deep/a.html")
    assert "Linked from" in text, "deep/a.html has no words 'Linked from'"
    same([target for target, _ in links("deep/a.html", text.split("Linked from")[1])][:3], ["d.html", "c.html", "b.html"])
    assert "Linked from" not in has(found, "c.html"), "c.html says 'Linked from', and nothing links to it"


@check(4, "the README names the links to headings and linked_from")
def _():
    text = open(os.path.join(REPO, "README.md"), encoding="utf-8").read()
    assert "linked_from" in text, "README.md does not mention 'linked_from'"
    assert re.search(r"\[\[[^\]\n]*#", text), "README.md shows no link to a heading, like [[page#heading]]"


def main():
    stage = int(sys.argv[2]) if len(sys.argv) > 2 else 4
    marks = {}
    for at, name, f in CHECKS:
        if at > stage:
            continue
        try:
            f()
            marks[name] = "pass"
        except AssertionError as e:
            marks[name] = str(e) or "failed"
        except Exception as e:
            marks[name] = f"{type(e).__name__}: {e}"
    shutil.rmtree(WORK, ignore_errors=True)
    print(json.dumps(marks, indent=2))


if __name__ == "__main__":
    main()
