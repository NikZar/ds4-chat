"""The built-in templates. A site replaces one by having a file of the same name in templates/.

    page     a page                          values: site, page
    index    the list of all the pages       values: site, pages
    tag      the pages of one tag            values: site, tag, pages
    tags     the list of the tags            values: site, tags
    head     the top of every file           included by the four above
    foot     the end of every file           included by the four above
    listing  a list of pages                 included by index and tag
"""

HEAD = """\
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<title>{{ heading }} - {{ site.title }}</title>
{% if site.feed %}
<link rel="alternate" type="application/rss+xml" href="{{ site.feed }}">
{% endif %}
</head>
<body>
<nav><a href="{{ site.home }}">{{ site.title }}</a> <a href="{{ site.tags }}">Tags</a></nav>
<main>
<h1>{{ heading }}</h1>
"""

FOOT = """\
</main>
</body>
</html>
"""

PAGE = """\
{% include "head" %}
{% if page.date %}
<p class="date">{{ page.date }}</p>
{% endif %}
{% if page.authors %}
<p class="authors">{{ page.authors | join ", " }}</p>
{% endif %}
{{ page.body | raw }}
{% if page.tags %}
<ul class="tags">
{% for tag in page.tags %}
<li><a href="{{ tag.url }}">{{ tag.name }}</a></li>
{% endfor %}
</ul>
{% endif %}
{% include "foot" %}
"""

INDEX = """\
{% include "head" %}
{% include "listing" %}
{% include "foot" %}
"""

TAG = """\
{% include "head" %}
{% include "listing" %}
{% include "foot" %}
"""

LISTING = """\
<ul class="pages">
{% for p in pages %}
<li><a href="{{ p.url }}">{{ p.title }}</a>{% if p.date %} <time>{{ p.date | iso }}</time>{% endif %}</li>
{% endfor %}
</ul>
"""

TAGS = """\
{% include "head" %}
<ul class="tags">
{% for tag in tags %}
<li><a href="{{ tag.url }}">{{ tag.name }}</a> ({{ tag.count }})</li>
{% endfor %}
</ul>
{% include "foot" %}
"""

TEMPLATES = {
    "head": HEAD,
    "foot": FOOT,
    "page": PAGE,
    "index": INDEX,
    "tag": TAG,
    "tags": TAGS,
    "listing": LISTING,
}
