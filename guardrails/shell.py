"""Splits shell code into the commands that it would start, without running anything."""

from __future__ import annotations

import re
from dataclasses import dataclass, field

UNKNOWN = "$"
"""Stands for a part of a word that only a shell can know, such as the result of $(...)."""

HEX = "[0-9a-fA-F]"
ESCAPE = re.compile(
    rf"\\(x{HEX}{{1,2}}|u{HEX}{{1,4}}|U{HEX}{{1,8}}|[0-7]{{1,3}}|.)", re.DOTALL
)
ESCAPED_LETTERS = {"a": "\a", "b": "\b", "f": "\f", "n": "\n", "r": "\r", "t": "\t", "v": "\v"}


@dataclass
class Script:
    commands: list[list[str]] = field(default_factory=lambda: [[]])
    substitutions: list[str] = field(default_factory=list)
    """Code inside $(...), `...`, <(...) and >(...), which the shell runs too."""
    inputs: list[str] = field(default_factory=list)
    """Text that a command reads from <<, or <<<."""
    outputs: list[str] = field(default_factory=list)
    """Files that a command writes to with > or >>."""


def parse(code: str) -> Script:
    """Raises ValueError when a quote or bracket is not closed."""
    return _Parser(code).parse()


def find_substitutions(text: str) -> list[str]:
    parser = _Parser(text)
    while start := re.compile(r"\$\(|`|\\").search(text, parser.position):
        parser.position = start.start()
        parser.step()
    return parser.script.substitutions


def decode_escapes(text: str) -> str:
    """Does what a shell does with the text in $'...'."""

    def decode(match: re.Match) -> str:
        code = match[1]
        if code[0] in "xuU" and len(code) > 1:
            return chr(int(code[1:], 16) % 0x110000)
        if code[0] in "01234567":
            return chr(int(code, 8))
        return ESCAPED_LETTERS.get(code, code)

    return ESCAPE.sub(decode, text)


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
        if self.at("\\\n"):
            self.position += 2
        elif self.at("$(", "<(", ">("):
            self.position += 2
            self.substitute(self.read_until_bracket_closes())
        elif character == "`":
            self.position += 1
            code = self.read_until("`", escapes=True)
            self.substitute(re.sub(r"\\([`$\\])", r"\1", code))
        elif self.at("$'"):
            self.position += 2
            self.add(decode_escapes(self.read_until("'", escapes=True)))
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
        elif self.at("((") and self.skip_arithmetic():
            pass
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

    def skip_arithmetic(self) -> bool:
        """Skips ((...)), where << and > are operators. A shell may start with (( as well."""
        end, depth = self.position + 2, 1
        while depth and end < len(self.code):
            depth += {"(": 1, ")": -1}.get(self.code[end], 0)
            end += 1
        if depth or self.code[end : end + 1] != ")":
            return False
        text = self.code[self.position + 2 : end - 1]
        self.script.substitutions.extend(find_substitutions(text))
        self.position = end + 1
        return True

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
        elif ">" in self.redirect:
            self.script.outputs.append(self.word)
        self.word = self.redirect = None
        self.word_is_quoted = False

    def end_command(self) -> None:
        self.end_word()
        self.script.commands.append([])

    def start_redirect(self) -> None:
        if self.word is not None and self.word.isdigit() and not self.word_is_quoted:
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

    def read_line(self) -> str:
        start, end = self.position, self.code.find("\n", self.position)
        end = len(self.code) if end == -1 else end
        self.position = end + 1
        return self.code[start:end]

    def read_heredocs(self) -> None:
        for end, is_quoted in self.heredocs:
            lines = []
            while self.position < len(self.code):
                line = self.read_line()
                while not is_quoted and (len(line) - len(line.rstrip("\\"))) % 2:
                    line = line[:-1] + self.read_line()
                if line.strip("\t") == end:
                    break
                lines.append(line)
            text = "\n".join(lines)
            self.script.inputs.append(text)
            if not is_quoted:
                self.script.substitutions.extend(find_substitutions(text))
        self.heredocs = []
