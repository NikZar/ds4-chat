"""The errors a person can cause. Each is shown as one line, without a traceback."""


class TallyError(Exception):
    """Something wrong in what was asked: a bad expression, a missing column, a bad file."""

    exit_code = 2


class ExpressionError(TallyError):
    """An expression that cannot be read. `position` is the character where reading stopped."""

    def __init__(self, message, position=None):
        if position is not None:
            message = f"{message} (at character {position + 1})"
        super().__init__(message)
        self.position = position


class ColumnError(TallyError):
    """A column that the table does not have."""

    def __init__(self, name, known):
        super().__init__(f"no column named {name!r}; the columns are: {', '.join(known)}")
        self.name = name


class DataError(TallyError):
    """A file that cannot be read as a table."""

    exit_code = 3
