"""Decides whether an AI agent may run a shell command. AGENTS.md describes the same rules."""

from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path, PurePosixPath

from guardrails.shell import UNKNOWN, parse
from guardrails.terraform_tests import find_unsafe_test

TERRAFORM_TOOLS = {"terraform", "tofu", "terragrunt"}
CLOUD_TOOLS = {"aws", "az", "azd"}
GUARDED_TOOLS = TERRAFORM_TOOLS | CLOUD_TOOLS | {"gh"}
SHELLS = {"bash", "dash", "fish", "ksh", "sh", "zsh"}
# These treat their arguments as text or paths and never start them.
TEXT_TOOLS = {
    "cat", "cp", "diff", "echo", "grep", "head", "ls", "mkdir", "mv", "printf", "rg", "rm", "sed",
    "tail", "touch", "wc",
}  # fmt: skip

ALLOWED_TERRAFORM_COMMANDS = {"fmt", "init", "providers", "test", "validate", "version"}
ALLOWED_GH_COMMANDS = {
    "issue": {"comment", "create", "list", "status", "view"},
    "pr": {"checkout", "checks", "comment", "create", "diff", "edit", "list", "status", "view"},
    "repo": {"clone", "list", "view"},
    "run": {"download", "list", "view", "watch"},
    "workflow": {"list", "view"},
}
GH_OPTIONS_WITH_VALUE = {"-R", "--repo", "--hostname"}

ASSIGNMENT = re.compile(r"\w+=")
SHELL_KEYWORDS = {"!", "{", "}", "do", "elif", "else", "if", "then", "time", "until", "while"}
GUARDED_NAME = re.compile(rf"\b({'|'.join(sorted(GUARDED_TOOLS))})\b")
CONTAINER_IMAGE = re.compile(
    r"(?:^|/)(terraform|opentofu|terragrunt|aws-cli|azure-cli)(?:[:@].*)?$", re.IGNORECASE
)
TOOL_IN_IMAGE = {"opentofu": "tofu", "aws-cli": "aws", "azure-cli": "az"}
MAIN_BRANCH = re.compile(r"(^|[:+/])main$")


@dataclass(frozen=True)
class Place:
    project: Path
    directories: frozenset[Path]
    """Every directory that the command may be in, because a `cd` can fail or end with a subshell."""

    def after_cd(self, target: str) -> Place:
        moved = {directory / target for directory in self.directories}
        return Place(self.project, self.directories | moved)

    def is_inside_project(self) -> bool:
        project = self.project.resolve()
        return all(
            path.resolve().is_relative_to(project) and not re.search(r"[$~]", str(path))
            for path in self.directories
        )


def find_violation(command: str, project: Path, directory: Path | None = None) -> str | None:
    """Returns why the command is refused, or None when it is allowed."""
    return check_code(command, Place(project, frozenset({directory or project})))


def check_code(command: str, place: Place) -> str | None:
    try:
        script = parse(command)
    except ValueError:
        if GUARDED_NAME.search(command):
            return "The command cannot be parsed, so it cannot be checked."
        return None

    code = list(script.substitutions)
    commands = [skip_prefix(words) for words in script.commands]
    if any(words and program_name(words[0]) in SHELLS for words in commands):
        # A shell runs whatever text reaches it, for example through a pipe.
        code += script.inputs + [" ".join(words[1:]) for words in commands if words]
    for part in code:
        if len(part) < len(command) and (violation := check_code(part, place)):
            return violation

    for words in script.commands:
        if any(word.startswith("TF_CLI_ARGS") for word in words):
            return "TF_CLI_ARGS changes what a Terraform command does."
    for words in commands:
        if violation := check_command(words, place):
            return violation
        if words and words[0] in {"cd", "pushd"}:
            place = place.after_cd(words[1] if len(words) > 1 else UNKNOWN)
    return None


def skip_prefix(words: list[str]) -> list[str]:
    for index, word in enumerate(words):
        if word not in SHELL_KEYWORDS and not ASSIGNMENT.match(word):
            return words[index:]
    return []


def program_name(word: str) -> str:
    """In lower case, because macOS starts `TERRAFORM` too."""
    if image := CONTAINER_IMAGE.search(word):
        return TOOL_IN_IMAGE.get(image[1].lower(), image[1].lower())
    return PurePosixPath(word).name.lower()


def check_command(words: list[str], place: Place) -> str | None:
    if not words:
        return None
    program, arguments = program_name(words[0]), words[1:]
    if program in GUARDED_TOOLS:
        return check_guarded_tool(program, arguments, place)
    if program == "git":
        return check_git(arguments)
    if not starts_other_programs(program, arguments):
        return None
    for index, word in enumerate(arguments):
        name = program_name(word)
        rest = arguments[index + 1 :]
        if name in GUARDED_TOOLS and (violation := check_guarded_tool(name, rest, place)):
            return violation
        if GUARDED_NAME.search(word) and re.search(r"\s", word):
            if violation := check_text(word, place):
                return violation
    return None


def starts_other_programs(program: str, arguments: list[str]) -> bool:
    if program == "find":
        return any(word.startswith(("-exec", "-ok")) for word in arguments)
    if program == "mise":
        return arguments[:1] in (["exec"], ["x"])
    return program not in TEXT_TOOLS


def check_text(text: str, place: Place) -> str | None:
    """Checks an argument that may be shell code, or code in another language that contains it."""
    parts = [text, *re.findall(r"[\"']([^\"']+)[\"']", text)]
    violations = (check_code(part, place) for part in parts)
    return next(filter(None, violations), None)


def check_guarded_tool(program: str, arguments: list[str], place: Place) -> str | None:
    if program in TERRAFORM_TOOLS:
        return check_terraform(arguments, place)
    if program == "gh":
        return check_gh(arguments)
    return f"Agents do not use '{program}'." if arguments else None


def check_terraform(arguments: list[str], place: Place) -> str | None:
    arguments = [re.sub(r"^--", "-", word) for word in arguments]
    words = [word for word in arguments if not word.startswith("-")]
    asks_for_help = {"-help", "-h"} & set(arguments) and "-" not in arguments
    if not words or asks_for_help:
        return None
    command = words[0]
    if command not in ALLOWED_TERRAFORM_COMMANDS:
        return f"Agents may not run 'terraform {command}'."
    if command == "providers" and words[1:2] != ["lock"]:
        return "Agents may only run 'terraform providers lock'."
    if command == "init":
        backend = {word for word in arguments if re.match(r"-backend(=|$)", word)}
        if backend != {"-backend=false"}:
            return "Agents may only run 'terraform init' with -backend=false."
    if command == "test":
        return check_terraform_test(arguments, place)
    return None


def check_terraform_test(arguments: list[str], place: Place) -> str | None:
    if any(word.startswith(("-cloud-run", "-test-directory")) for word in arguments):
        return "Agents may only run the tests in this project, on this machine."
    for word in arguments:
        if word.startswith("-chdir="):
            place = place.after_cd(word[len("-chdir=") :])
    if not place.is_inside_project():
        return "Agents may only run 'terraform test' in a directory of this project."
    return find_unsafe_test(place.project)


def check_gh(arguments: list[str]) -> str | None:
    words: list[str] = []
    previous = ""
    for argument in arguments:
        if not argument.startswith("-") and previous not in GH_OPTIONS_WITH_VALUE:
            words.append(argument)
        previous = argument
    if not words or "--help" in arguments:
        return None
    group, command = [*words, ""][:2]
    if command in ALLOWED_GH_COMMANDS.get(group, set()):
        return None
    return f"Agents may not run 'gh {group} {command}'."


def check_git(arguments: list[str]) -> str | None:
    if "push" in arguments and any(MAIN_BRANCH.search(word) for word in arguments):
        return "Agents may not push to 'main'."
    return None
