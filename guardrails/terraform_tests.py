"""Finds tests that would create real infrastructure, because they do not mock every provider."""

from __future__ import annotations

import re
import sys
from pathlib import Path

PROVIDER = r'provider\s+"?[\w-]+"?'
TEXT_OR_COMMENT = re.compile(r"\"|/\*|(?:#|//)[^\n]*|<<-?\s*([\w-]+)")


class UnreadableCodeError(Exception):
    pass


def find_unsafe_test(project: Path) -> str | None:
    test_files = [*project.rglob("*.tftest.*"), *project.rglob("*.tofutest.*")]
    for test_file in sorted(test_files):
        if ".terraform" in test_file.parts:
            continue
        try:
            problem = find_problem(test_file)
        except UnreadableCodeError as error:
            problem = f"{error} cannot be checked"
        if problem:
            name = test_file.relative_to(project)
            return f"{name} could create real infrastructure: {problem}."
    return None


def find_problem(test_file: Path) -> str | None:
    if test_file.suffix != ".hcl":
        raise UnreadableCodeError(test_file.name)
    code = read_code(test_file)
    refuse_unusual_code(code, test_file.name)
    if re.search(r'^\s*provider\s+"?\w', code, re.MULTILINE):
        return "it uses a real provider"
    if re.search(r'^\s*backend\s+"?\w', code, re.MULTILINE):
        return "it writes a state to a backend"
    directory = test_file.parent.parent if test_file.parent.name == "tests" else test_file.parent
    seen: set[Path] = set()
    providers = find_providers(directory, seen)
    for body in blocks(r"module", code):
        providers |= find_providers(directory / local_source(body), seen)
    missing = providers - mocked_providers(code)
    return f"it does not mock {', '.join(sorted(missing))}" if missing else None


def mocked_providers(code: str) -> set[str]:
    names = re.findall(r'^\s*mock_provider\s+"?([\w-]+)', code, re.MULTILINE)
    bodies = blocks(r'mock_provider\s+"?[\w-]+"?', code)
    # A mock with an alias leaves the default provider real.
    return {
        name
        for name, body in zip(names, bodies)
        if not re.search(r"^\s*alias\s*=", body, re.MULTILINE)
    }


def find_providers(directory: Path, seen: set[Path]) -> set[str]:
    """Lists the providers of a directory and of the local modules that it uses."""
    directory = directory.resolve()
    if directory in seen:
        return set()
    seen.add(directory)
    if any(directory.glob("*.tf.json")) or any(directory.glob("*.tofu*")):
        raise UnreadableCodeError(f"the JSON or OpenTofu code in {directory.name}")
    code = "\n".join(map(read_code, sorted(directory.glob("*.tf"))))
    refuse_unusual_code(code, directory.name)
    if any(re.search(r"^\s*alias\s*=", body, re.MULTILINE) for body in blocks(PROVIDER, code)):
        raise UnreadableCodeError(f"the provider with an alias in {directory.name}")
    # The only resource of Terraform itself reaches nothing. Its data source reads a real state.
    code = re.sub(r'^\s*resource\s+"?terraform_data\b', "", code, flags=re.MULTILINE)
    providers = set(
        re.findall(r'^\s*(?:resource|data|ephemeral|action)\s+"?([a-z0-9]+)_', code, re.MULTILINE)
    )
    providers |= set(re.findall(r'^\s*provider\s+"?([\w-]+)', code, re.MULTILINE))
    for body in blocks(r'module\s+"?[\w-]+"?', code):
        providers |= find_providers(directory / local_source(body), seen)
    return providers


def refuse_unusual_code(code: str, name: str) -> None:
    """These could reach a real provider or start a program, so a person must run such tests."""
    for pattern, what in {
        r"(^|[\s{,])providers?\s*=(?!=)": "the choice of a provider",
        r'^\s*provisioner\s+"?\w': "the provisioner",
    }.items():
        if re.search(pattern, code, re.MULTILINE):
            raise UnreadableCodeError(f"{what} in {name}")


def local_source(module_body: str) -> str:
    source = re.search(r'\bsource\s*=\s*"([^"]+)"', module_body)
    if source is None or not source[1].startswith("."):
        raise UnreadableCodeError(f"the module '{source[1] if source else '?'}'")
    return source[1]


def blocks(header: str, code: str) -> list[str]:
    """Returns what is between the braces of every block with this header."""
    bodies = []
    for match in re.finditer(rf"^\s*{header}\s*\{{", code, re.MULTILINE):
        end, depth = match.end(), 1
        while depth and end < len(code):
            depth += {"{": 1, "}": -1}.get(code[end], 0)
            end += 1
        bodies.append(code[match.end() : end - 1])
    return bodies


def read_code(path: Path) -> str:
    """Returns the code without comments, and without the parts of a text that look like code."""
    code, kept, position = path.read_text(), [], 0
    while token := TEXT_OR_COMMENT.search(code, position):
        kept.append(code[position : token.start()])
        position = token.end()
        if token[0] == '"':
            position = end_of_text(code, position)
            # Terraform needs no space before a text, but the patterns in this file do.
            kept.append(" " + re.sub(r"[{}\n]", "", code[token.start() : position]))
        elif token[0].startswith("<<"):
            end = re.compile(rf"^[ \t]*{re.escape(token[1])}[ \t]*$", re.MULTILINE)
            last_line = end.search(code, position)
            if last_line is None:
                raise UnreadableCodeError(path.name)
            position = last_line.end()
            kept.append('""')
        elif token[0] == "/*":
            position = code.find("*/", position) + 2
            if position == 1:
                raise UnreadableCodeError(path.name)
    return "".join(kept) + code[position:]


def end_of_text(code: str, position: int) -> int:
    """Finds the closing quote, past every ${...}, which can contain quotes of its own."""
    depth = 0
    while position < len(code):
        if code[position] == "\\" and not depth:
            position += 1
        elif code.startswith(("$${", "%%{"), position) and not depth:
            position += 2
        elif code.startswith(("${", "%{"), position) and not depth:
            depth, position = 1, position + 1
        elif code[position] == '"':
            if not depth:
                return position + 1
            position = end_of_text(code, position + 1) - 1
        elif code[position] == "\n" and not depth:
            break
        elif depth:
            depth += {"{": 1, "}": -1}.get(code[position], 0)
        position += 1
    raise UnreadableCodeError("a text that is not closed")


if __name__ == "__main__":
    unsafe_test = find_unsafe_test(Path.cwd())
    sys.exit(f"Refused: {unsafe_test}" if unsafe_test else 0)
