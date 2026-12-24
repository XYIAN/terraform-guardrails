"""Decides whether an AI agent may run a shell command. AGENTS.md describes the same rules."""

import re
import shlex
from collections.abc import Iterator
from pathlib import Path, PurePosixPath

TERRAFORM_TOOLS = {"terraform", "tofu", "terragrunt"}
CLOUD_TOOLS = {"aws", "az", "azd"}
# These only read or move files, so a word after them is a path or a text and never a program.
FILE_TOOLS = {"cat", "cd", "cp", "diff", "git", "grep", "head", "ls", "mkdir", "mv", "rg", "rm", "tail", "wc"}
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
ASSIGNMENT = re.compile(r"\w+=")
GUARDED_NAME = re.compile(r"\b(terraform|tofu|terragrunt|aws|az|azd)\b")
CONTAINER_IMAGE = re.compile(r"(^|/)(terraform|opentofu|terragrunt|aws-cli|azure-cli)(:[\w.-]+)?$")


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
    program = next((word for word in words if not ASSIGNMENT.match(word)), "")
    can_start_programs = program_name(program) not in FILE_TOOLS
    for index, word in enumerate(words):
        arguments = words[index + 1 :]
        if can_start_programs and (
            violation := check_program(program_name(word), arguments, project)
        ):
            return violation
        if is_nested_command(words, index) and (violation := find_violation(nested(word), project)):
            return violation
    return None


def program_name(word: str) -> str:
    if image := CONTAINER_IMAGE.search(word):
        return {"opentofu": "tofu", "aws-cli": "aws", "azure-cli": "az"}.get(image[2], image[2])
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
    if program in CLOUD_TOOLS and arguments:
        return f"Agents do not use '{program}'."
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
    for test_file in sorted(project.rglob("*.tftest.*")):
        if ".terraform" in test_file.parts:
            continue
        if reason := find_reason_not_to_run(test_file):
            return f"{test_file.relative_to(project)} could create real infrastructure: {reason}"
    return None


def find_reason_not_to_run(test_file: Path) -> str | None:
    content = test_file.read_text()
    if re.search(r'^\s*provider\s+"', content, flags=re.MULTILINE):
        return "it uses a real provider."
    mocked = set(re.findall(r'^\s*mock_provider\s+"(\w+)"', content, flags=re.MULTILINE))
    directory = test_file.parent.parent if test_file.parent.name == "tests" else test_file.parent
    try:
        missing = find_providers(directory, set()) - mocked
    except UnreadableModuleError as error:
        return f"the module '{error}' cannot be checked."
    if missing:
        return f"it does not mock {', '.join(sorted(missing))}."
    return None


class UnreadableModuleError(Exception):
    pass


def find_providers(directory: Path, seen: set[Path]) -> set[str]:
    """Lists the providers of a directory and of the local modules that it uses."""
    directory = directory.resolve()
    if directory in seen:
        return set()
    seen.add(directory)
    code = "\n".join(path.read_text() for path in sorted(directory.glob("*.tf")))
    providers = set(re.findall(r'^\s*(?:resource|data|ephemeral)\s+"([a-z0-9]+)_', code, re.MULTILINE))
    providers |= set(re.findall(r'^\s*provider\s+"(\w+)"', code, re.MULTILINE))
    for block in re.findall(r'^\s*module\s+"[^"]+"\s*\{(.*?)^\}', code, re.MULTILINE | re.DOTALL):
        source = re.search(r'^\s*source\s*=\s*"([^"]+)"', block, re.MULTILINE)
        if source is None or not source[1].startswith("."):
            raise UnreadableModuleError(source[1] if source else "?")
        providers |= find_providers(directory / source[1], seen)
    return providers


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
