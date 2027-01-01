"""The fields of a page on top of those that folio.conf gives to every page."""


def layered(below, above):
    """The fields of two layers as one dict.

    A list written in the upper layer is added to the list of the lower one; any other value
    takes the place of the one below. A field that only one of the two has is taken as it is.
    """
    merged = dict(below)
    for name, field in above.items():
        under = merged.get(name)
        if under is not None and under.is_list:
            under.extend(field)
        else:
            merged[name] = field
    return merged
