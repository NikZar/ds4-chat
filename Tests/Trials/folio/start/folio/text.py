"""Small things done to pieces of text: escaping, slugs, and the ways to write a date."""

import unicodedata

MONTHS = ["January", "February", "March", "April", "May", "June", "July",
          "August", "September", "October", "November", "December"]
DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]


# Escaping

def escape(text):
    """Text made safe inside HTML and XML, between tags and in an attribute in double quotes."""
    return (str(text).replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace('"', "&quot;"))


# Names

def slug(text):
    """A piece of text as it is written in an address: 'Crème brûlée, 2 ways' is 'creme-brulee-2-ways'.

    Letters lose their accents and their capitals, and whatever is not a letter or a digit
    becomes one hyphen. Empty when nothing is left.
    """
    plain = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode("ascii").lower()
    words = "".join(c if c.isalnum() else " " for c in plain).split()
    return "-".join(words)


def title_from_name(name):
    """The title of a page that gives none: 'bread/rye-loaf' is 'Rye loaf'."""
    words = name.rsplit("/", 1)[-1].replace("-", " ").replace("_", " ").strip()
    return words[:1].upper() + words[1:]


# Dates. The words are ours, so that they are the same in every country.

def long_date(day):
    """1 March 2024"""
    return f"{day.day} {MONTHS[day.month - 1]} {day.year}"


def feed_date(day):
    """Fri, 01 Mar 2024 00:00:00 +0000, as feeds want it."""
    return f"{DAYS[day.weekday()]}, {day.day:02d} {MONTHS[day.month - 1][:3]} {day.year} 00:00:00 +0000"


def plural(count, word):
    """'1 page', '2 pages'."""
    return f"{count} {word}" if count == 1 else f"{count} {word}s"
