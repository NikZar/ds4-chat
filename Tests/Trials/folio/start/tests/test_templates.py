import datetime
import unittest

from folio.errors import FolioError
from folio.render import Templates
from folio.views import View

from tests.helpers import folder


class Thing(View):
    shown = ("name", "items")

    def __init__(self, name, items=()):
        self.name = name
        self.items = list(items)
        self.hidden = "hidden"


class TemplateTests(unittest.TestCase):
    def fill(self, text, others=None, **values):
        files = {"templates/main.html": text}
        for name, other in (others or {}).items():
            files[f"templates/{name}.html"] = other
        return Templates(folder(self, files)).fill("main", values)

    def mistake(self, text, **values):
        with self.assertRaises(FolioError) as caught:
            self.fill(text, **values)
        return str(caught.exception)

    def test_values_are_escaped(self):
        self.assertEqual(self.fill("{{ x }} {{ x | raw }}", x="<a>"), "&lt;a&gt; <a>")

    def test_missing_values_and_dates(self):
        self.assertEqual(self.fill("[{{ x }}] {{ day }} {{ day | iso }}", x=None, day=datetime.date(2024, 3, 1)),
                         "[] 1 March 2024 2024-03-01")

    def test_filters(self):
        self.assertEqual(self.fill('{{ x | join " | " | upper }} {{ x | count }} {{ y | default "none" }}', x=["a", "b"], y=""),
                         "A | B 2 none")

    def test_loops(self):
        things = [Thing("one", "ab"), Thing("two", "c")]
        text = "{% for t in things %}{{ t.name }}:{% for i in t.items %}{{ i }}{% endfor %};{% endfor %}"
        self.assertEqual(self.fill(text, things=things), "one:ab;two:c;")

    def test_the_name_of_a_loop_ends_with_it(self):
        self.assertEqual(self.fill("{% for x in xs %}{{ x }}{% endfor %}{{ x }}", x="out", xs=["in"]), "inout")

    def test_choices(self):
        text = "{% if x %}yes{% else %}no{% endif %}{% if not x %}!{% endif %}"
        self.assertEqual(self.fill(text, x=["a"]), "yes")
        self.assertEqual(self.fill(text, x=[]), "no!")

    def test_a_tag_takes_the_end_of_its_line(self):
        self.assertEqual(self.fill("{% if x %}\na\n{% endif %}\nb\n", x=True), "a\nb\n")

    def test_include(self):
        self.assertEqual(self.fill('<{% include "part" %}>', {"part": "{{ x }}"}, x="a"), "<a>")
        self.assertIn("includes itself", self.mistake('{% include "main" %}'))

    def test_mistakes_say_where(self):
        self.assertEqual(self.mistake("a\n{{ y }}", x=1), "templates/main.html:2: there is no 'y' here; the names are: x")
        self.assertEqual(self.mistake("{{ x.hidden }}", x=Thing("a")), "templates/main.html:1: 'x' has no 'hidden'; it has: name, items")
        self.assertIn("main.html:1: there is no filter 'big'", self.mistake("{{ x | big }}", x=1))
        self.assertIn("main.html:2: this {% for %} is not closed", self.mistake("\n{% for a in x %}", x=[]))
        self.assertIn("main.html:1: {% endif %} closes nothing", self.mistake("{% endif %}"))


if __name__ == "__main__":
    unittest.main()
