"""Finds tests that would create real infrastructure, because they do not mock every provider."""

from __future__ import annotations

import re
from pathlib import Path


class UnreadableCodeError(Exception):
    pass


def find_unsafe_test(project: Path) -> str | None:
    for test_file in sorted(project.rglob("*.tftest.*")):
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
    code = remove_comments(test_file.read_text())
    if re.search(r'^\s*provider\s+"?\w', code, re.MULTILINE):
        return "it uses a real provider"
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
    if any(directory.glob("*.tf.json")):
        raise UnreadableCodeError(f"the JSON in {directory.name}")
    code = remove_comments("\n".join(path.read_text() for path in sorted(directory.glob("*.tf"))))
    providers = set(
        re.findall(r'^\s*(?:resource|data|ephemeral)\s+"?([a-z0-9]+)_', code, re.MULTILINE)
    )
    providers |= set(re.findall(r'^\s*provider\s+"?([\w-]+)', code, re.MULTILINE))
    for body in blocks(r'module\s+"?[\w-]+"?', code):
        providers |= find_providers(directory / local_source(body), seen)
    return providers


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


def remove_comments(code: str) -> str:
    code = re.sub(r"/\*.*?\*/", "", code, flags=re.DOTALL)
    return re.sub(r"(^|\s)(#|//).*", r"\1", code)
