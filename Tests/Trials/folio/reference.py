"""The exercise solved, one stage at a time: used only to prove the grader.

    python3 reference.py REPO STAGE     changes REPO from stage STAGE-1 to stage STAGE

The agent never sees this file: only `start/` is copied into the folder it works in.
"""

import pathlib
import sys


def edit(repo, name, pairs):
    path = pathlib.Path(repo) / name
    text = path.read_text(encoding="utf-8")
    for old, new in pairs:
        assert text.count(old) == 1, (name, old[:60], text.count(old))
        text = text.replace(old, new)
    path.write_text(text, encoding="utf-8")


def stage1(repo):
    edit(repo, "folio/fields.py", [(
        '''    def extend(self, other):
        """Puts the items of another field after those of this one."""
        for item in other.value:
            if item not in self.value:
                self.value.append(item)
''',
        '''    def followed_by(self, other):
        """A new field with the items of another after those of this one."""
        items = self.value + [item for item in other.value if item not in self.value]
        return Field(self.name, items, other.file, other.line)
''')])
    edit(repo, "folio/layers.py", [("            under.extend(field)", "            merged[name] = under.followed_by(field)")])
    edit(repo, "folio/tags.py", [(
        '''            tag = found.get(name)
            if tag is None:
                tag = found[name] = Tag(name)
''',
        '''            tag = found.get(slug(name))
            if tag is None:
                tag = found[slug(name)] = Tag(name)
''')])
    edit(repo, "folio/site.py", [
        ("from .tags import collect\n", "from .tags import collect\nfrom .text import slug\n"), (
            '''        """The tags of a page, in the order it gives them."""
        by_name = {tag.name: tag for tag in self.tags}
        return [by_name[name] for name in page.tags]
''',
            '''        """The tags of a page, each once, in the order it gives them."""
        by_slug = {tag.slug: tag for tag in self.tags}
        return [by_slug[one] for one in dict.fromkeys(slug(name) for name in page.tags)]
''')])
    edit(repo, "README.md", [(
        "Two things that would be written in the same file,",
        "Two tags with the same slug, such as `Slow food` and `slow food`, are the same tag. It is written as the first page\n"
        "that has it, in the order of the site, writes it.\n\n"
        "Two things that would be written in the same file,")])


def stage2(repo):
    edit(repo, "folio/fields.py", [
        ('    "feed": _yes_no,\n', '    "feed": _yes_no,\n    "draft": _yes_no,\n    "aliases": _names,\n'), (
            '''def _yes_no(value):''',
            '''def _names(value):
    names = _list(value)
    for name in names:
        if any(part in ("", ".", "..") for part in name.split("/")):
            raise ValueError(f"{name!r} cannot be the name of a page")
    return names


def _yes_no(value):''')])
    edit(repo, "folio/page.py", [(
        '''    @property
    def in_feed(self):''',
        '''    @property
    def is_draft(self):
        return self._value("draft", False)

    @property
    def aliases(self):
        """The names that the page had before."""
        return self._value("aliases", [])

    @property
    def in_feed(self):''')])
    edit(repo, "folio/site.py", [(
        '''    def __init__(self, root, config, pages):
        self.root = root
        self.config = config
''',
        '''    def __init__(self, root, config, pages, drafts=False):
        self.root = root
        self.config = config
        self.left_out = set()
        if not drafts:
            for page in pages:
                if page.is_draft:
                    self.left_out.update([page.name, *page.aliases])
            pages = [page for page in pages if not page.is_draft]
'''), (
        '''        self._by_name = {page.name: page for page in self.pages}
''',
        '''        self._by_name = {alias: page for page in self.pages for alias in page.aliases}
        self._by_name.update({page.name: page for page in self.pages})
'''),
        ('"""The page with this name, or None."""', '"""The page with this name, or that had it before, or None."""'),
        ("def load_site(root):\n    \"\"\"The site in this folder.\"\"\"", "def load_site(root, drafts=False):\n    \"\"\"The site in this folder, with or without its drafts.\"\"\""),
        ("return Site(root, config, pages)", "return Site(root, config, pages, drafts)")])
    edit(repo, "folio/links.py", [(
        '''        if page is None:
''',
        '''        if page is None and name in self.site.left_out:
            raise FolioError(f"the page {name!r} is a draft, and cannot be linked to", self.page.file, line)
        if page is None:
''')])
    edit(repo, "folio/cli.py", [
        ('''with pages/ inside")
''', '''with pages/ inside")
    parser.add_argument("--drafts", action="store_true", help="treat the drafts like the other pages")
'''),
        ('''    page = site.find(args.name)
    if page is None:''', '''    page = site.find(args.name)
    if page is None or page.name != args.name:'''),
        ("load_site(args.src)", "load_site(args.src, args.drafts)")])
    edit(repo, "folio/builtin.py", [
        ('''TEMPLATES = {
''', '''MOVED = """\\
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta http-equiv="refresh" content="0; url={{ page.url }}">
<title>{{ page.title }}</title>
</head>
<body>
<p>This page is now <a href="{{ page.url }}">{{ page.title }}</a>.</p>
</body>
</html>
"""

TEMPLATES = {
    "moved": MOVED,
'''),
        ("    head     the top", "    moved    the file for an old name         values: site, page\n    head     the top")])
    edit(repo, "folio/build.py", [
        ("    _index(site, templates, output)\n    _tags", "    _aliases(site, templates, output)\n    _index(site, templates, output)\n    _tags"), (
            '''def _index(site, templates, output):''',
            '''def _aliases(site, templates, output):
    """A small file for each old name of a page, that leads to the page."""
    for page in site.pages:
        for name in page.aliases:
            place = Place(name + ".html")
            values = {"site": SiteView(site, place), "page": PageView(site, page, place)}
            output.add(place.output, templates.fill("moved", values), f"the alias {name!r} of {page.file}")


def _index(site, templates, output):''')])
    edit(repo, "README.md", [
        ("| `feed` | `yes` or `no`: whether a page with a date is in the feed. It is, without this field |\n",
         "| `feed` | `yes` or `no`: whether a page with a date is in the feed. It is, without this field |\n"
         "| `draft` | `yes` or `no`: a draft is left out of everything, and a link to it is a mistake, without `--drafts` |\n"
         "| `aliases` | The names the page had before. Each gets a file that leads to the page, and links can use it |\n"),
        ("A mistake in the site is told in one line", "Every command takes `--drafts`, that treats the drafts like the other pages.\n\nA mistake in the site is told in one line")])


def stage3(repo):
    edit(repo, "folio/config.py", [('    "feed_items": (_count, 10),\n', '    "feed_items": (_count, 10),\n    "per_page": (_count, None),\n')])
    edit(repo, "folio/build.py", [(
        '''def _index(site, templates, output):
    place = Place(INDEX)
    values = {
        "site": SiteView(site, place),
        "pages": [PageView(site, page, place) for page in site.pages],
        "heading": site.config.title,
    }
    output.add(INDEX, templates.fill("index", values), "the index")
''',
        '''def _parts(site, pages, first):
    """A list of pages cut as `per_page` says: for each file its place, its pages, and the urls of the
    files before and after. `first` is the name of the first file."""
    size = site.config.per_page or max(len(pages), 1)
    parts = [pages[at:at + size] for at in range(0, len(pages), size)] or [[]]
    names = [first] + [first[:-len(".html")] + f"-{number}.html" for number in range(2, len(parts) + 1)]
    for i, part in enumerate(parts):
        place = Place(names[i])
        newer = place.to(names[i - 1]) if i > 0 else None
        older = place.to(names[i + 1]) if i + 1 < len(names) else None
        yield place, {
            "site": SiteView(site, place),
            "pages": [PageView(site, page, place) for page in part],
            "newer": newer,
            "older": older,
        }


def _index(site, templates, output):
    for place, values in _parts(site, site.pages, INDEX):
        values["heading"] = site.config.title
        output.add(place.output, templates.fill("index", values), "the index")
'''), (
        '''        place = Place(tag.output)
        view = TagView(site, tag, place)
        values = {"site": SiteView(site, place), "tag": view, "pages": view.pages, "heading": tag.name}
        output.add(tag.output, templates.fill("tag", values), f"the tag {tag.name!r}")
''',
        '''        for place, values in _parts(site, tag.pages, tag.output):
            values.update(tag=TagView(site, tag, place), heading=tag.name)
            output.add(place.output, templates.fill("tag", values), f"the tag {tag.name!r}")
'''),
        ('"""One file for each tag,', '"""The files of each tag,')])
    edit(repo, "folio/blocks.py", [
        ('_FENCE = "```"\n', '_FENCE = "```"\n_MORE = "<!-- more -->"\n'),
        ("nothing for a rule.", "nothing for a rule, and for `more`, the end of the summary."), (
            '''            elif _RULE.match(self.line):
''',
            '''            elif self.line.strip() == _MORE:
                found.append(Block("more", self.number))
                self.at += 1
            elif _RULE.match(self.line):
'''),
        ("or self.at_table())", "or self.at_table()\n                or line.strip() == _MORE)"),
        ('''def _quote(block, linker):''', '''def _more(block, linker):
    return ""


def _quote(block, linker):'''),
        ('    "rule": _rule,\n', '    "rule": _rule,\n    "more": _more,\n')])
    edit(repo, "folio/page.py", [(
        '''

def make_page(''',
        '''
    @property
    def summary(self):
        """The blocks before the line that ends the summary; none when there is no such line."""
        for i, block in enumerate(self.blocks):
            if block.kind == "more":
                return self.blocks[:i]
        return []


def make_page(''')])
    edit(repo, "folio/views.py", [
        ('"authors", "tags", "body")', '"authors", "tags", "body", "summary")'), (
            '''

class TagView(View):''',
            '''
    @property
    def summary(self):
        """What is before the end of the summary, as HTML; empty when the page does not say where it ends."""
        return blocks.render(self._page.summary, Linker(self._site, self._page, self._place))


class TagView(View):''')])
    edit(repo, "folio/feed.py", [
        ("blocks.render(page.blocks, Linker(site, page, place))", "blocks.render(page.summary or page.blocks, Linker(site, page, place))")])
    edit(repo, "folio/builtin.py", [
        ("{% if p.date %} <time>{{ p.date | iso }}</time>{% endif %}</li>", "{% if p.date %} <time>{{ p.date | iso }}</time>{% endif %}\n{{ p.summary | raw }}</li>"), (
            '''{% endfor %}
</ul>
"""

TAGS = ''',
            '''{% endfor %}
</ul>
{% if newer %}
<a href="{{ newer }}">Newer</a>
{% endif %}
{% if older %}
<a href="{{ older }}">Older</a>
{% endif %}
"""

TAGS = '''),
        ("values: site, pages\n", "values: site, pages, newer, older\n"),
        ("values: site, tag, pages\n", "values: site, tag, pages, newer, older\n")])
    edit(repo, "README.md", [
        ("| `feed_items` | How many pages the feed has at most, 10 by default |\n",
         "| `feed_items` | How many pages the feed has at most, 10 by default |\n"
         "| `per_page` | How many pages a file of the index or of a tag shows; the others go in `index-2.html` and so on |\n"),
        ("`site`, `pages`, `heading` |", "`site`, `pages`, `heading`, `newer`, `older` |"),
        ("`site`, `tag`, `pages`, `heading` |", "`site`, `tag`, `pages`, `heading`, `newer`, `older` |"),
        ("`tags`, `body` (HTML) |", "`tags`, `body` (HTML), `summary` (HTML) |"),
        ("Everything else, HTML too,", "A line with only `<!-- more -->` ends the summary of the page, that the lists and the feed show.\n\nEverything else, HTML too,")])


def stage4(repo):
    edit(repo, "folio/blocks.py", [
        ("from .text import escape\n", "from .text import escape, slug\n"),
        ("import render_inline\n", "import plain_text, render_inline\n"),
        ("        self.level = level\n", "        self.level = level\n        self.id = None\n"), (
            '''# Writing
''',
            '''def name_headings(blocks):
    """Gives each heading its id. The result is a dict from the ids to the texts, without the marks."""
    found = {}
    seen = {}

    def walk(blocks):
        for block in blocks:
            if block.kind == "quote":
                walk(block.content)
            elif block.kind == "heading":
                text = plain_text(block.content)
                name = slug(text) or "section"
                seen[name] = seen.get(name, 0) + 1
                block.id = name if seen[name] == 1 else f"{name}-{seen[name]}"
                found.setdefault(block.id, text)

    walk(blocks)
    return found


# Writing
'''),
        ('return f"<h{block.level}>{inside}', 'return f\'<h{block.level} id="{block.id}">{inside}'),
        ('</h{block.level}>\\n"', "</h{block.level}>\\n'")])
    edit(repo, "folio/inline.py", [(
        '''def _write(m, line, linker):''',
        '''def plain_text(text):
    """A piece of text without its marks."""
    def inside(m):
        if m.lastgroup in ("code", "plain"):
            return m.group(m.lastgroup)
        if m.lastgroup in ("image", "link"):
            return plain_text(m.group(m.lastgroup + "_text"))
        return plain_text(m.group(m.lastgroup))

    return _MARKS.sub(inside, text)


def _write(m, line, linker):''')])
    edit(repo, "folio/page.py", [(
        '''            self._blocks = blocks.parse(self.body, self.file, self.body_line)
        return self._blocks
''',
        '''            self._blocks = blocks.parse(self.body, self.file, self.body_line)
            self._headings = blocks.name_headings(self._blocks)
        return self._blocks

    @property
    def headings(self):
        """The headings: a dict from the id of each to its text."""
        self.blocks
        return self._headings
''')])
    edit(repo, "folio/links.py", [(
        '''        """The url of a page, and the text for a link that gives none."""
        page = self.find(name, line)
        return self.place.to(page.output), page.title
''',
        '''        """The url of a page or of a heading, as `page#heading`, and the text for a link that gives none."""
        name, mark, heading = (part.strip() for part in name.partition("#"))
        page = self.find(name, line) if name or not mark else self.page
        url = self.place.to(page.output)
        if not mark:
            return url, page.title
        if heading not in page.headings:
            raise FolioError(f"there is no heading {heading!r} in the page {page.name!r}", self.page.file, line)
        return f"{url}#{heading}", page.headings[heading]
'''), (
        '''def links_of(site, page):''',
        '''def links_back(site):
    """The pages that link to each page, by its name, in the order of the site."""
    found = {page.name: [] for page in site.pages}
    for page in site.pages:
        for target in links_of(site, page):
            if target is not page and page not in found[target.name]:
                found[target.name].append(page)
    return found


def links_of(site, page):''')])
    edit(repo, "folio/views.py", [
        ("from .links import Linker\n", "from .links import Linker, links_back\n"),
        ('"body", "summary")', '"body", "summary", "linked_from")'), (
            '''

class TagView(View):''',
            '''
    @property
    def linked_from(self):
        """The other pages whose text links to this one."""
        if self._site.links_back is None:
            self._site.links_back = links_back(self._site)
        return [PageView(self._site, page, self._place) for page in self._site.links_back[self.name]]


class TagView(View):''')])
    edit(repo, "folio/site.py", [("        self.tags = collect(self.pages)\n", "        self.tags = collect(self.pages)\n        self.links_back = None\n")])
    edit(repo, "folio/builtin.py", [(
        '''{% endfor %}
</ul>
{% endif %}
{% include "foot" %}
''',
        '''{% endfor %}
</ul>
{% endif %}
{% if page.linked_from %}
<p>Linked from</p>
<ul class="linked-from">
{% for p in page.linked_from %}
<li><a href="{{ p.url }}">{{ p.title }}</a></li>
{% endfor %}
</ul>
{% endif %}
{% include "foot" %}
''')])
    edit(repo, "README.md", [
        ("  shows another text. A link to a page that is not there is a mistake.\n",
         "  shows another text. A link to a page that is not there is a mistake.\n"
         "- `[[bread/rye-loaf#first-day]]`, a link to a heading of the page, and `[[#first-day]]`, to one of the page itself. The\n"
         "  id of a heading is the slug of its text; the second with the same slug gets `-2` at the end.\n"),
        ("`summary` (HTML) |", "`summary` (HTML), `linked_from` (the pages that link to it) |")])


if __name__ == "__main__":
    {"1": stage1, "2": stage2, "3": stage3, "4": stage4}[sys.argv[2]](sys.argv[1])
