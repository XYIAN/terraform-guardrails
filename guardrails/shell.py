"""Splits shell code into the commands that it would start, without running anything."""

from __future__ import annotations

from dataclasses import dataclass, field

UNKNOWN = "$"
"""Stands for a part of a word that only a shell can know, such as the result of $(...)."""


@dataclass
class Script:
    commands: list[list[str]] = field(default_factory=lambda: [[]])
    substitutions: list[str] = field(default_factory=list)
    """Code inside $(...), `...`, <(...) and >(...), which the shell runs too."""
    inputs: list[str] = field(default_factory=list)
    """Text that a command reads from <<, or <<<."""


def parse(code: str) -> Script:
    """Raises ValueError when a quote or bracket is not closed."""
    return _Parser(code.replace("\\\n", "")).parse()


def find_substitutions(text: str) -> list[str]:
    parser = _Parser(text)
    while parser.position < len(text):
        if parser.at("$(", "`", "\\"):
            parser.step()
        else:
            parser.position += 1
    return parser.script.substitutions


class _Parser:
    def __init__(self, code: str, position: int = 0):
        self.code = code
        self.position = position
        self.script = Script()
        self.word: str | None = None
        self.redirect: str | None = None
        self.word_is_quoted = False
        self.heredocs: list[tuple[str, bool]] = []

    def parse(self) -> Script:
        while self.position < len(self.code):
            self.step()
        self.end_word()
        return self.script

    def step(self) -> None:
        character = self.code[self.position]
        if self.at("$(", "<(", ">("):
            self.position += 2
            self.substitute(self.read_until_bracket_closes())
        elif character == "`":
            self.position += 1
            self.substitute(self.read_until("`", escapes=True))
        elif self.at("$'"):
            self.position += 2
            escaped = self.read_until("'", escapes=True)
            self.add(escaped.encode("latin-1", "backslashreplace").decode("unicode_escape"))
        elif self.at('$"'):
            self.position += 1
        elif character == "'":
            self.position += 1
            self.word_is_quoted = True
            self.add(self.read_until("'"))
        elif character == '"':
            self.position += 1
            self.word_is_quoted = True
            self.read_double_quotes()
        elif character == "\\":
            self.word_is_quoted = True
            self.add(self.code[self.position + 1 : self.position + 2])
            self.position += 2
        elif character == "#" and self.word is None:
            end = self.code.find("\n", self.position)
            self.position = len(self.code) if end == -1 else end
        elif character in "<>" or self.at("&>"):
            self.start_redirect()
        elif character in ";|&()\n":
            self.position += 1
            self.end_command()
            if character == "\n":
                self.read_heredocs()
        elif character.isspace():
            self.position += 1
            self.end_word()
        else:
            self.position += 1
            self.add(character)

    def at(self, *texts: str) -> bool:
        return self.code.startswith(texts, self.position)

    def add(self, text: str) -> None:
        self.word = (self.word or "") + text

    def substitute(self, code: str) -> None:
        self.script.substitutions.append(code)
        self.add(UNKNOWN)

    def end_word(self) -> None:
        if self.word is None:
            return
        if self.redirect is None:
            self.script.commands[-1].append(self.word)
        elif self.redirect == "<<<":
            self.script.inputs.append(self.word)
        elif self.redirect.startswith("<<"):
            self.heredocs.append((self.word, self.word_is_quoted))
        self.word = self.redirect = None
        self.word_is_quoted = False

    def end_command(self) -> None:
        self.end_word()
        self.script.commands.append([])

    def start_redirect(self) -> None:
        if self.word is not None and self.word.isdigit():
            self.word = None
        self.end_word()
        start = self.position
        while self.position < len(self.code) and self.code[self.position] in "<>&|":
            self.position += 1
        self.redirect = self.code[start : self.position]
        if self.redirect == "<<" and self.at("-"):
            self.position += 1

    def read_until(self, end: str, escapes: bool = False) -> str:
        start = self.position
        while self.code[self.position : self.position + 1] != end:
            if self.position >= len(self.code):
                raise ValueError(f"{end} is not closed")
            self.position += 2 if escapes and self.at("\\") else 1
        self.position += 1
        return self.code[start : self.position - 1]

    def read_until_bracket_closes(self) -> str:
        start = self.position
        inner = _Parser(self.code, start)
        depth = 1
        while depth:
            if inner.position >= len(self.code):
                raise ValueError("( is not closed")
            depth += {"(": 1, ")": -1}.get(self.code[inner.position], 0)
            inner.step()
        self.position = inner.position
        return self.code[start : self.position - 1]

    def read_double_quotes(self) -> None:
        self.add("")
        while not self.at('"'):
            if self.position >= len(self.code):
                raise ValueError('" is not closed')
            if self.at("$(", "`", "\\"):
                self.step()
            else:
                self.add(self.code[self.position])
                self.position += 1
        self.position += 1

    def read_heredocs(self) -> None:
        for end, is_quoted in self.heredocs:
            lines = []
            while self.position < len(self.code):
                line, _, _ = self.code[self.position :].partition("\n")
                self.position += len(line) + 1
                if line.strip("\t") == end:
                    break
                lines.append(line)
            text = "\n".join(lines)
            self.script.inputs.append(text)
            if not is_quoted:
                self.script.substitutions.extend(find_substitutions(text))
        self.heredocs = []
