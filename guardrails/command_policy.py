"""Decides whether an AI agent may run a shell command. AGENTS.md describes the same rules."""

import re
import shlex
from collections.abc import Iterator
from pathlib import Path, PurePosixPath

TERRAFORM_TOOLS = {"terraform", "tofu", "terragrunt"}
ALLOWED_TERRAFORM_COMMANDS = {"fmt", "init", "providers", "test", "validate", "version"}
REFUSED_TEST_OPTIONS = ("-cloud-run", "-test-directory")
REFUSED_GH_COMMANDS = {
    ("api",),
    ("pr", "merge"),
    ("run", "rerun"),
    ("workflow", "enable"),
    ("workflow", "run"),
}
GH_OPTIONS_WITH_VALUE = {"-R", "--repo", "--hostname"}

SEPARATOR = re.compile(r"[();<>|&`\n]+")
SUBSTITUTION = re.compile(r"\$\(|<\(|>\(|`")
GUARDED_NAME = re.compile(r"\b(terraform|tofu|terragrunt|aws)\b")
CONTAINER_IMAGE = re.compile(r"(^|/)(terraform|opentofu|terragrunt|aws-cli)(:[\w.-]+)?$")


def find_violation(command: str, project: Path) -> str | None:
    """Returns why the command is refused, or None when it is allowed."""
    try:
        for words in split_into_commands(command):
            if violation := check_words(words, project):
                return violation
    except ValueError:
        if GUARDED_NAME.search(command):
            return "The command cannot be parsed, so it cannot be checked."
    return None


def split_into_commands(command: str) -> Iterator[list[str]]:
    lexer = shlex.shlex(command.replace("\\\n", " "), posix=True, punctuation_chars="();<>|&`\n")
    lexer.whitespace = " \t\r"
    lexer.whitespace_split = True
    lexer.commenters = ""
    words: list[str] = []
    for word in lexer:
        if SEPARATOR.fullmatch(word):
            yield words
            words = []
        else:
            words.append(word)
    yield words


def check_words(words: list[str], project: Path) -> str | None:
    for index, word in enumerate(words):
        arguments = words[index + 1 :]
        if violation := check_program(program_name(word), arguments, project):
            return violation
        if is_nested_command(words, index) and (violation := find_violation(nested(word), project)):
            return violation
    return None


def program_name(word: str) -> str:
    if image := CONTAINER_IMAGE.search(word):
        return {"opentofu": "tofu", "aws-cli": "aws"}.get(image[2], image[2])
    return PurePosixPath(word).name


def is_nested_command(words: list[str], index: int) -> bool:
    follows_shell_option = index > 0 and re.fullmatch(r"-[a-z]*c", words[index - 1]) is not None
    runs_shell = any(program_name(word) in {"bash", "dash", "sh", "zsh"} for word in words[:index])
    follows_eval = "eval" in words[:index]
    return (
        (follows_shell_option and runs_shell)
        or follows_eval
        or SUBSTITUTION.search(words[index]) is not None
    )


def nested(word: str) -> str:
    return SUBSTITUTION.sub(";", word)


def check_program(program: str, arguments: list[str], project: Path) -> str | None:
    if program in TERRAFORM_TOOLS:
        return check_terraform(arguments, project)
    if program == "aws" and arguments:
        return "Agents do not use the AWS command line."
    if program == "gh":
        return check_gh(arguments)
    return None


def check_terraform(arguments: list[str], project: Path) -> str | None:
    command = next((word for word in arguments if not word.startswith("-")), None)
    if command is None:
        return None
    if command not in ALLOWED_TERRAFORM_COMMANDS:
        return f"Agents may not run 'terraform {command}'."
    if command == "init" and "-backend=false" not in arguments:
        return "Agents may only run 'terraform init' with -backend=false."
    if command == "test":
        return check_terraform_test(arguments, project)
    return None


def check_terraform_test(arguments: list[str], project: Path) -> str | None:
    if any(word.startswith(REFUSED_TEST_OPTIONS) for word in arguments):
        return "Agents may only run the tests in this project, on this machine."
    for path in find_unmocked_tests(project):
        return f"{path} does not mock AWS, so 'terraform test' could create real infrastructure."
    return None


def find_unmocked_tests(project: Path) -> list[Path]:
    return [
        path.relative_to(project)
        for path in sorted(project.rglob("*.tftest.*"))
        if ".terraform" not in path.parts and not uses_only_mocks(path.read_text())
    ]


def uses_only_mocks(test_file: str) -> bool:
    has_mock = re.search(r'^\s*mock_provider\s+"aws"', test_file, flags=re.MULTILINE)
    has_real = re.search(r'^\s*provider\s+"', test_file, flags=re.MULTILINE)
    return has_mock is not None and has_real is None


def check_gh(arguments: list[str]) -> str | None:
    words: list[str] = []
    previous = ""
    for argument in arguments:
        if not argument.startswith("-") and previous not in GH_OPTIONS_WITH_VALUE:
            words.append(argument)
        previous = argument
    for refused in REFUSED_GH_COMMANDS:
        if tuple(words[: len(refused)]) == refused:
            return f"Agents may not run 'gh {' '.join(refused)}'."
    return None
