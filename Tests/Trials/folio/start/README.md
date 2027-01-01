# folio

A small builder of static sites, from the command line. Python 3 and nothing else.

    python3 -m folio build SRC OUT

reads the site in the folder SRC and writes it, as HTML files, in the folder OUT. `example/` is a small site to try it on.

## Commands

| Command | What it does |
| --- | --- |
| `build SRC OUT` | Makes the site and writes it in OUT. Files already in OUT that are not of the site are left alone |
| `list SRC` | The pages in the order of the site, one a line: date (`-` without one), name, title, with a tab between them |
| `show SRC NAME` | The fields of the page NAME with the defaults applied, one a line: name, a tab, value (`-` without one) |
| `tags SRC` | The tags in alphabetical order, one a line: name, a tab, how many pages have it |
| `links SRC` | The links between pages, one a line: the page the link is in, a tab, the page it leads to |

A mistake in the site is told in one line on the standard error, and ends with exit code 2:

    folio: pages/bread/rye-loaf.md:12: there is no page 'bread/spelt' to link to

that is the file as a path from SRC, the line when one line is to blame, and what is wrong. A file or a folder that
cannot be read or written ends with 3. When there is a mistake, nothing at all is written in OUT.

## The folder of a site

| Path | What it is |
| --- | --- |
| `folio.conf` | The options of the site, and the fields given to every page |
| `pages/` | The pages, files ending in `.md`, also in folders |
| `templates/` | Templates that take the place of the built-in ones |
| `static/` | Files copied as they are to the top of OUT |

The name of a page is its path in `pages/` without the `.md`. The page `bread/rye-loaf` is written in
`bread/rye-loaf.html`. Besides the pages, `build` writes `index.html`, the list of all the pages; `tags/index.html`,
the list of the tags; `tags/NAME.html` for each tag, where NAME is the slug of the tag; and `feed.xml`.

The slug of a text is how it is written in an address: without accents and capitals, and with one hyphen in place of
whatever is not a letter or a digit. `Crème brûlée, 2 ways` is `creme-brulee-2-ways`.

Two things that would be written in the same file, such as a page and a tag, are a mistake.

## folio.conf

    title = A small kitchen
    address = https://example.org/kitchen

    [defaults]
    authors = The editors

| Option | What it is |
| --- | --- |
| `title` | The title of the site |
| `address` | Where the site will be. Without it there is no feed |
| `order` | The order of the site: `newest` (the default) or `title` |
| `feed_items` | How many pages the feed has at most, 10 by default |

With `newest` the page with the latest date comes first, pages of the same day go by title, and those without a date
come last, by title.

`[defaults]` holds fields, the same that a page has at its top, and gives them to every page. When a page has the
field too, its value takes the place of the default; but in a field that is a list (`tags` and `authors`) the items
of the page are added after those of the default.

## Pages

    ---
    title: Rye loaf
    date: 2024-03-01
    tags: rye, slow food
    ---
    The text of the page.

| Field | What it is |
| --- | --- |
| `title` | The title. Without it, one is made from the name of the page |
| `date` | The day, as 2024-03-31 |
| `tags` | The tags, with commas between them |
| `authors` | Who wrote it, with commas between them |
| `template` | The template to use in place of `page` |
| `feed` | `yes` or `no`: whether a page with a date is in the feed. It is, without this field |

The text is a small part of Markdown:

- Headings, from `#` to `####`; paragraphs; lists with `-` or `1.`; quotes with `>`; `---` for a line across.
- Code between two lines of three backquotes, kept as it is.
- Tables: rows written `| a | b |`, the second one made of dashes, `---:` for a column set to the right and `:---:`
  for one in the middle.
- `**strong**`, `*emphasis*`, and code between two backquotes. A backslash before a mark keeps it as it is.
- `[text](address)` and `![text](address)`. An address without `http:` or the like is a path from the top of the site,
  as in `![a loaf](pictures/loaf.png)`, whatever the folder of the page.
- `[[bread/rye-loaf]]`, a link to the page with this name that shows its title, and `[[bread/rye-loaf|my loaf]]`, that
  shows another text. A link to a page that is not there is a mistake.

Everything else, HTML too, is text, and is escaped.

Links inside the site are relative, so that it works in any folder. In the feed they are whole, with the address of
the site at the start.

## Templates

A file `templates/NAME.html` takes the place of the built-in template NAME, or is one more that a page can ask for
with the field `template`.

| Template | For | Values |
| --- | --- | --- |
| `page` | A page | `site`, `page`, `heading` |
| `index` | The list of all the pages | `site`, `pages`, `heading` |
| `tag` | The pages of one tag | `site`, `tag`, `pages`, `heading` |
| `tags` | The list of the tags | `site`, `tags`, `heading` |

The built-in ones include three more: `head`, `foot` and `listing`.

- `{{ page.title }}` writes a value, escaped; `{{ page.body | raw }}` writes it as it is, which is for HTML.
- Filters: `raw`, `upper`, `lower`, `count`, `join ", "`, `default "text"`, and `iso`, for a date as 2024-03-31.
- `{% for p in pages %} ... {% endfor %}`, `{% if page.date %} ... {% else %} ... {% endif %}`, `{% if not page.date %}`.
- `{% include "head" %}`.

| Value | What it has |
| --- | --- |
| `site` | `title`, `address`, and the urls `home`, `tags` and `feed` |
| a page | `name`, `title`, `url`, `date`, `authors`, `tags`, `body` (HTML) |
| a tag | `name`, `url`, `count`, `pages` |

The urls are right for the file the template is writing. A name that does not exist is a mistake.

## Tests

    python3 -m unittest discover -s tests
